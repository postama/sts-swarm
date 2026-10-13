"""Heart's cumulative HP damage budget; source: powers/BGInvinciblePower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGInvinciblePower", (), enemy_hp_loss_budget=True,
                        reapply_stacks=1, prevents_weak=True)
