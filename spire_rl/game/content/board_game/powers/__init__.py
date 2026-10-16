"""Playable power definitions from the pinned board-game mod."""

from ....definitions import PowerDefinition
from .amplify import POWER as AMPLIFY
from .akabeko import POWER as AKABEKO
from .accuracy import POWER as ACCURACY
from .a_thousand_cuts import POWER as A_THOUSAND_CUTS
from .energy_up import POWER as ENERGY_UP
from .envenom import POWER as ENVENOM
from .establishment import POWER as ESTABLISHMENT
from .loop import POWER as LOOP
from .mayhem import POWER as MAYHEM
from .noxious_fumes import POWER as NOXIOUS_FUMES
from .noxious_fumes_aoe import POWER as NOXIOUS_FUMES_AOE
from .like_water import POWER as LIKE_WATER
from .metallicize_2 import POWER as METALLICIZE_2
from .orb_end_of_turn import POWER as ORB_END_OF_TURN
from .orb_evoke import POWER as ORB_EVOKE
from .static_discharge import POWER as STATIC_DISCHARGE
from .temporary_retain_cards import POWER as TEMPORARY_RETAIN_CARDS
from .curl_up import POWER as CURL_UP
from .berserk import POWER as BERSERK
from .burst import POWER as BURST
from .buffer import POWER as BUFFER
from .battle_hymn import POWER as BATTLE_HYMN
from .beat_of_death import POWER as BEAT_OF_DEATH
from .combust import POWER as COMBUST
from .conclusion import POWER as CONCLUSION
from .corruption import POWER as CORRUPTION
from .dark_embrace import POWER as DARK_EMBRACE
from .deva_form import POWER as DEVA_FORM
from .devotion import POWER as DEVOTION
from .double_attack import POWER as DOUBLE_ATTACK
from .echo_form import POWER as ECHO_FORM
from .invincible_player import POWER as INVINCIBLE_PLAYER
from .invincible_enemy import POWER as INVINCIBLE_ENEMY
from .intangible_enemy import POWER as INTANGIBLE_ENEMY
from .infinite_blades import POWER as INFINITE_BLADES
from .storm import POWER as STORM
from .study import POWER as STUDY
from .trigger_any_die_ability import POWER as TRIGGER_ANY_DIE_ABILITY
from .trigger_two_die_ability import POWER as TRIGGER_TWO_DIE_ABILITY
from .wraith_form import POWER as WRAITH_FORM
from .triple_attack import POWER as TRIPLE_ATTACK
from .orb_walker import POWER as ORB_WALKER
from .omega import POWER as OMEGA
from .one_turn_retain_cards import POWER as ONE_TURN_RETAIN_CARDS
from .anger import POWER as ANGER
from .after_image import POWER as AFTER_IMAGE
from .painful_stabs import POWER as PAINFUL_STABS
from .free_card import POWER as FREE_CARD
from .foresight import POWER as FORESIGHT
from .free_attack import POWER as FREE_ATTACK
from .distraction import POWER as DISTRACTION
from .panache import POWER as PANACHE
from .sadistic import POWER as SADISTIC
from .simmering_fury import POWER as SIMMERING_FURY
from .slow import POWER as SLOW
from .spiker import POWER as SPIKER
from .flight import POWER as FLIGHT
from .shifting import POWER as SHIFTING
from .conjure_blade import POWER as CONJURE_BLADE
from .apotheosis import POWER as APOTHEOSIS
from .rushdown import POWER as RUSHDOWN
from .juggernaut import POWER as JUGGERNAUT
from .the_bomb import POWER as THE_BOMB, UPGRADED_POWER as THE_BOMB_UPGRADED
from .time_warp import POWER as TIME_WARP
from .thievery import POWER as THIEVERY
from .confusion import POWER as CONFUSION
from .zero_damage import POWER as ZERO_DAMAGE
from .uncapped_strength import POWER as UNCAPPED_STRENGTH
from .curiosity import POWER as CURIOSITY
from .electro import POWER as ELECTRO
from .explosive import POWER as EXPLOSIVE
from .reactive import POWER as REACTIVE
from .poison_proccer import POWER as POISON_PROCCER
from .poison import POWER as POISON
from .corpse_explosion import POWER as CORPSE_EXPLOSION
from .spore_cloud import POWER as SPORE_CLOUD
from .regrow import POWER as REGROW
from .weak import POWER as WEAK
from .vulnerable import POWER as VULNERABLE
from .vulnerable_watch_player import POWER as VULNERABLE_WATCH_PLAYER
from .dexterity import POWER as DEXTERITY
from .champ_phase2_warning import POWER as CHAMP_PHASE2_WARNING
from .time_eater_phase2_warning import POWER as TIME_EATER_PHASE2_WARNING
from .different_rows import POWER as DIFFERENT_ROWS
from .surrounded import POWER as SURROUNDED
from .trigger_charons_ashes import POWER as TRIGGER_CHARONS_ASHES
from .mode_shift import POWER as MODE_SHIFT

POWERS: dict[str, PowerDefinition] = {
    power.key: power for power in (ACCURACY, A_THOUSAND_CUTS, AFTER_IMAGE, AKABEKO, AMPLIFY, ANGER, APOTHEOSIS, BATTLE_HYMN, BEAT_OF_DEATH, BERSERK, BURST, BUFFER, CHAMP_PHASE2_WARNING, CURL_UP, DARK_EMBRACE,
                                    COMBUST, CONCLUSION, CONJURE_BLADE, CONFUSION, CORPSE_EXPLOSION, CORRUPTION, CURIOSITY, DEXTERITY, DEVA_FORM, DEVOTION, DISTRACTION, DOUBLE_ATTACK, ECHO_FORM, ELECTRO, ENERGY_UP, ENVENOM, ESTABLISHMENT, FREE_ATTACK, FREE_CARD,
                                    EXPLOSIVE, FLIGHT, FORESIGHT, INVINCIBLE_PLAYER, INVINCIBLE_ENEMY,
                                    INTANGIBLE_ENEMY, DIFFERENT_ROWS,
                                    INFINITE_BLADES, JUGGERNAUT,
                                    LIKE_WATER, LOOP, MAYHEM, METALLICIZE_2, MODE_SHIFT, NOXIOUS_FUMES, NOXIOUS_FUMES_AOE, ONE_TURN_RETAIN_CARDS, OMEGA, ORB_END_OF_TURN, ORB_EVOKE, ORB_WALKER,
                                    PAINFUL_STABS, POISON, POISON_PROCCER, REACTIVE, REGROW, RUSHDOWN, SADISTIC, SHIFTING, SIMMERING_FURY, SLOW, SPIKER, SPORE_CLOUD,
                                    PANACHE, SURROUNDED, TRIGGER_CHARONS_ASHES,
                                    STATIC_DISCHARGE, STORM, STUDY, TEMPORARY_RETAIN_CARDS, TRIGGER_ANY_DIE_ABILITY,
                                    TRIGGER_TWO_DIE_ABILITY, TRIPLE_ATTACK, VULNERABLE,
                                    VULNERABLE_WATCH_PLAYER, WEAK, WRAITH_FORM,
                                    THE_BOMB, THE_BOMB_UPGRADED, THIEVERY, TIME_WARP,
                                    TIME_EATER_PHASE2_WARNING,
                                    UNCAPPED_STRENGTH, ZERO_DAMAGE)
}
