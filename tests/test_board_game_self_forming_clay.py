from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BuyPurchaseOffer, ChooseCourierDeck, EffectType,
                           EndTurn, EnemyDefinition, Resource, UseRelic,
                           begin_combat, legal_actions, new_game, new_run, step)
from spire_rl.game.content.board_game.relics import (RELICS, SELF_FORMING_CLAY,
                                                      THE_COURIER)


def test_self_forming_clay_requires_actual_hp_loss_then_gains_three_block_once():
    state = new_game(deck=(), relics=(SELF_FORMING_CLAY,), enemy_attack=1)
    state.block = 1
    blocked = step(state, EndTurn())
    assert blocked.player_hp == state.player_hp
    assert UseRelic(0) not in legal_actions(blocked)
    damaged = step(blocked, EndTurn())
    assert damaged.player_hp == state.player_hp - 1
    assert UseRelic(0) in legal_actions(damaged)
    used = step(damaged, UseRelic(0))
    assert used.block == 3
    assert used.relic_uses == [1]
    assert UseRelic(0) not in legal_actions(used)


def test_self_forming_clay_encodes_hp_condition_and_block_gain():
    assert RELICS[SELF_FORMING_CLAY.key] is SELF_FORMING_CLAY
    tokens = mechanic_tokens(SELF_FORMING_CLAY)
    assert any(t.kind == 58 and t.resource == Resource.PLAYER_HP for t in tokens)
    assert any(t.effect_type == EffectType.GAIN_BLOCK and t.amount > 0
               for t in tokens)


def test_self_forming_clay_bought_after_hp_loss_can_gain_block():
    run = new_run((), {}, player_hp=10, gold=8, relics=(THE_COURIER,),
                  relic_deck=(SELF_FORMING_CLAY.key,))
    combat = begin_combat(run, EnemyDefinition("clay-dummy", 20, 1))
    hurt = step(combat, EndTurn())
    assert hurt.player_hp == combat.player_hp - 1
    offered = step(step(hurt, UseRelic(0)), ChooseCourierDeck("relic"))
    bought = step(offered, BuyPurchaseOffer())
    assert UseRelic(1) in legal_actions(bought)
    used = step(bought, UseRelic(1))
    assert used.block == 3
