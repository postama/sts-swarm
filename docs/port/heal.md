# Healing

The base heal operation adds HP, bounded by the participant's maximum HP, and
reports actual rather than requested recovery. HP, Block and healing remain
distinct typed quantities. This implements the bounded-healing relationship
required by PROJECT_SPEC.md and agrees with Python's player and enemy HEAL
branches in `game/engine.py`. Rulebook v2.30 p.6 describes the HP track and healing;
this is not a claim of a full printed-card audit.

Tests cover both participant roles, zero/partial/excess healing, unrelated Block
preservation, quantity composition and execution/preview agreement. Healing
restrictions, revival eligibility, combat termination, max-HP changes, triggered
reactions, and run/campfire integration remain separate work. The low-level
resolver is not a legal action interface and must not be treated as permission
to heal a dead combatant.
