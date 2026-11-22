# Power stack replacement

Power definitions may set `stacking: :replace` (default `:add`). Positive applications then
set the current group count to the applied count, subject to the same optional
maximum; ordinary Powers still add stacks. Requested amount, before/after count
and signed actual change remain separate consequences. Applying a smaller
positive count can therefore reduce a replacement Power without a separate
removal operation. Group IDs never select this arithmetic.

Zero application remains a no-op, matching Python's `APPLY_POWER` guard. It
neither creates an absent instance nor resets an existing group to zero. This
is reference behavior rather than an inferred printed rule. Ordinary explicit
partial/full removal remains unchanged. New applications synchronize future
trigger bindings; already-queued bodies retain their captured stack count.

The source is Python `PowerDefinition.replace_stacks_on_apply` and its actual
resolver, plus inspected pinned `BGTimeWarpPower.stackPower` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, which sets the new allowance.
No on-application callback, minimum stack bound or Time Warp entity is claimed
implemented by this metadata alone.

`scripts.port_power_replace_fixtures` captures 96 Python count/presence outcomes
across additive/replacement policies, no cap/cap 3, absent/small/large initial
amounts, zero/smaller/larger applications and two seeds. Its Python Power has an
unfired end-turn trigger solely to satisfy that implementation's constructor;
the comparison concerns applications, counts and RNG. Native tests verify
signed changes, exact previews, worker exchange, old queued versus newly bound
amounts, identity-independent mechanics and strict policy metadata.
