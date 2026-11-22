# Chosen X costs and captured play quantities

The [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
printed p.7, allows choosing how much Energy to spend on an X-cost card,
including zero. Its effect uses the chosen amount. This is a choice, not an
instruction to spend all current Energy. Page 19 separately requires copies to
reuse the original X without payment; copies remain a later behavior port.

`CardCost.x/1` is an explicit cost alternative to ordinary typed Energy cost
expressions. Its minimum defaults to zero; card-specific restrictions can set a
literal minimum. The maximum is current available Energy. The mechanics tree
includes typed minimum, available-Energy maximum, free-play value and discard
ordering. X is never encoded as a negative Energy amount. Existing fixed-cost
expressions retain their representation and contextual cost evaluation.

An X action includes `Action.play_card(copy, target, x_energy)` with an explicit
integer choice. Legal actions enumerate affordable values. Omitted X, excessive
payments and X supplied for a fixed-cost card are illegal. Payment happens once
through the ordinary Energy resolver. `Quantity.played_card(:x_energy)` is a
typed Energy expression captured at play start, then explicitly convertible to
Block, Weak, Poison, counts or other units. Gains/spending later in printed text
and suspended target decisions cannot change that value. The same bound body
drives execution, model-facing consequences, previews and worker replay.

Free physical plays use X zero without payment, including nested free plays and
explicit body overrides. Their card context stays separate from a parent's X.
This follows Python autoplay and pinned `actions/BGXCostCardAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`; fresh official evidence for free-X
interactions is pending. Card-specific minimums do not block a forced free play.
For reference-only energy-descending discard order, Python maps X to sort key
eleven (`10 - (-1)`). This corrects the earlier X-last interpretation without
representing X as negative Energy. Ties retain source order. This pile ordering is not claimed as an
official requirement.

`scripts.port_x_cost_fixtures` executes 16 generic Python scenarios and all 96
legal X/target outcomes across zero/one minimums, Energy zero/one/three/six and
seeds. The card gains Energy after payment, then applies Weak X and Poison X+1;
comparisons verify those quantities do not read the changed Energy. Native tests
cover illegal inputs, zero-value lifecycle, pending target exchange after an
Energy change, nested free X contexts, selected-copy ordering and full combat
action/state exchange. Strict codecs require the X action field and reject
missing cost semantics or substituted free-play values. Renaming preserves the
mechanics tree. These checks do not establish learned arithmetic or transfer.

This mechanic does not complete the X-card catalog. Miracles as an additional
payment source, X-effect bonuses, cost overrides from Powers/statuses and copied
X plays remain separate ports. Named cards require their own source checks and
focused behavioral evidence before being counted as converted.
