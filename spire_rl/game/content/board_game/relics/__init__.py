"""Playable relic definitions, added only after source and simulation checks."""

from ....definitions import RelicDefinition
from .akabeko import RELIC as AKABEKO
from .anchor import RELIC as ANCHOR
from .astrolabe import RELIC as ASTROLABE
from .bag_of_preparation import RELIC as BAG_OF_PREPARATION
from .bird_faced_urn import RELIC as BIRD_FACED_URN
from .black_blood import RELIC as BLACK_BLOOD
from .blue_candle import RELIC as BLUE_CANDLE
from .calling_bell import RELIC as CALLING_BELL
from .charons_ashes import RELIC as CHARONS_ASHES
from .blood_vial import RELIC as BLOOD_VIAL
from .cracked_core import RELIC as CRACKED_CORE
from .cursed_key import RELIC as CURSED_KEY
from .dead_branch import RELIC as DEAD_BRANCH
from .discarded_old_coin import RELIC as DISCARDED_OLD_COIN
from .discarded_hallway_event import RELIC as DISCARDED_HALLWAY_EVENT
from .discarded_merchant_event import RELIC as DISCARDED_MERCHANT_EVENT
from .dollys_mirror import RELIC as DOLLYS_MIRROR
from .duality import RELIC as DUALITY
from .du_vu_doll import RELIC as DU_VU_DOLL
from .ectoplasm import RELIC as ECTOPLASM
from .empty_cage import RELIC as EMPTY_CAGE
from .enchiridion import RELIC as ENCHIRIDION
from .burning_blood import RELIC as BURNING_BLOOD
from .calipers import RELIC as CALIPERS
from .captains_wheel import RELIC as CAPTAINS_WHEEL
from .centennial_puzzle import RELIC as CENTENNIAL_PUZZLE
from .coffee_dripper import RELIC as COFFEE_DRIPPER
from .frozen_core import RELIC as FROZEN_CORE
from .fusion_hammer import RELIC as FUSION_HAMMER
from .gambling_chip import RELIC as GAMBLING_CHIP
from .golden_idol import RELIC as GOLDEN_IDOL
from .golden_eye import RELIC as GOLDEN_EYE
from .gremlin_horn import RELIC as GREMLIN_HORN
from .happy_flower import RELIC as HAPPY_FLOWER
from .horn_cleat import RELIC as HORN_CLEAT
from .holy_water import RELIC as HOLY_WATER
from .incense_burner import RELIC as INCENSE_BURNER
from .ice_cream import RELIC as ICE_CREAM
from .ink_bottle import RELIC as INK_BOTTLE
from .lantern import RELIC as LANTERN
from .loaded_die import RELIC as LOADED_DIE
from .mark_of_pain import RELIC as MARK_OF_PAIN
from .mercury_hourglass import RELIC as MERCURY_HOURGLASS
from .meat_on_the_bone import RELIC as MEAT_ON_THE_BONE
from .miracles import RELIC as MIRACLES
from .molten_egg import RELIC as MOLTEN_EGG
from .mutagenic_strength import RELIC as MUTAGENIC_STRENGTH
from .mummified_hand import RELIC as MUMMIFIED_HAND
from .necronomicon import RELIC as NECRONOMICON
from .nilrys_codex import RELIC as NILRYS_CODEX
from .ninja_scroll import RELIC as NINJA_SCROLL
from .oddly_smooth_stone import RELIC as ODDLY_SMOOTH_STONE
from .old_coin import RELIC as OLD_COIN
from .peace_pipe import RELIC as PEACE_PIPE
from .pandoras_box import RELIC as PANDORAS_BOX
from .omamori import RELIC as OMAMORI
from .orichalcum import RELIC as ORICHALCUM
from .orrery import RELIC as ORRERY
from .pen_nib import RELIC as PEN_NIB
from .pocketwatch import RELIC as POCKETWATCH
from .prismatic_shard import RELIC as PRISMATIC_SHARD
from .red_mask import RELIC as RED_MASK
from .red_skull import RELIC as RED_SKULL
from .regal_pillow import RELIC as REGAL_PILLOW
from .ring_of_the_serpent import RELIC as RING_OF_THE_SERPENT
from .runic_pyramid import RELIC as RUNIC_PYRAMID
from .snake_ring import RELIC as SNAKE_RING
from .snecko_eye import RELIC as SNECKO_EYE
from .sozu import RELIC as SOZU
from .self_forming_clay import RELIC as SELF_FORMING_CLAY
from .secret_portal import RELIC as SECRET_PORTAL
from .shivs import RELIC as SHIVS
from .strike_dummy import RELIC as STRIKE_DUMMY
from .ssserpent_head import RELIC as SSSERPENT_HEAD
from .stone_calendar import RELIC as STONE_CALENDAR
from .sundial import RELIC as SUNDIAL
from .the_abacus import RELIC as THE_ABACUS
from .the_boot import RELIC as THE_BOOT
from .the_courier import RELIC as THE_COURIER
from .tiny_house import RELIC as TINY_HOUSE
from .toolbox import RELIC as TOOLBOX
from .toxic_egg import RELIC as TOXIC_EGG
from .tungsten_rod import RELIC as TUNGSTEN_ROD
from .vajra import RELIC as VAJRA
from .war_paint import RELIC as WAR_PAINT
from .wrist_blade import RELIC as WRIST_BLADE
from .white_beast import RELIC as WHITE_BEAST
from .whetstone import RELIC as WHETSTONE
from .wing_boots import RELIC as WING_BOOTS

RELICS: dict[str, RelicDefinition] = {
    relic.key: relic for relic in (AKABEKO, ANCHOR, ASTROLABE, BAG_OF_PREPARATION, BIRD_FACED_URN,
                                   CALLING_BELL,
                                   BLACK_BLOOD, BLUE_CANDLE, BLOOD_VIAL,
                                   CRACKED_CORE, CURSED_KEY, DEAD_BRANCH, DISCARDED_OLD_COIN, DISCARDED_HALLWAY_EVENT, DISCARDED_MERCHANT_EVENT, DOLLYS_MIRROR, DUALITY, DU_VU_DOLL, ECTOPLASM, EMPTY_CAGE, ENCHIRIDION,
                                   BURNING_BLOOD, CALIPERS, CAPTAINS_WHEEL, CENTENNIAL_PUZZLE, CHARONS_ASHES, FROZEN_CORE, FUSION_HAMMER,
                                   COFFEE_DRIPPER, GAMBLING_CHIP, GOLDEN_EYE, GOLDEN_IDOL, GREMLIN_HORN, HAPPY_FLOWER, HORN_CLEAT, HOLY_WATER,
                                   ICE_CREAM, INCENSE_BURNER, INK_BOTTLE,
                                   LANTERN, LOADED_DIE, MARK_OF_PAIN,
                                   MEAT_ON_THE_BONE, MERCURY_HOURGLASS, MIRACLES, MOLTEN_EGG, MUMMIFIED_HAND, MUTAGENIC_STRENGTH, NECRONOMICON,
                                   NILRYS_CODEX, NINJA_SCROLL,
                                   ODDLY_SMOOTH_STONE, OLD_COIN, OMAMORI, ORICHALCUM, ORRERY, PANDORAS_BOX, PEACE_PIPE, PEN_NIB,
                                   POCKETWATCH, PRISMATIC_SHARD, RED_MASK, RED_SKULL, REGAL_PILLOW, RING_OF_THE_SERPENT, RUNIC_PYRAMID, SNAKE_RING, SNECKO_EYE,
                                   SECRET_PORTAL, SELF_FORMING_CLAY, SHIVS, SOZU, SSSERPENT_HEAD, STRIKE_DUMMY,
                                   STONE_CALENDAR, SUNDIAL,
                                   THE_ABACUS, THE_BOOT, THE_COURIER, TINY_HOUSE, TOOLBOX, TOXIC_EGG, TUNGSTEN_ROD, VAJRA, WAR_PAINT, WHETSTONE, WING_BOOTS, WRIST_BLADE, WHITE_BEAST)
}
