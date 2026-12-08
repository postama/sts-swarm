defmodule Spire.Quantity do
  @moduledoc "Typed numerical expressions shared by execution and mechanic representation."
  alias Spire.{CardFilter, Catalog, State, Target}
  import Spire.Target, only: [is_target: 1]

  @units [
    :damage,
    :hp,
    :block,
    :energy,
    :gold,
    :count,
    :strength,
    :weak,
    :vulnerable,
    :poison,
    :die_face
  ]
  @resource_units %{
    hp: :hp,
    max_hp: :hp,
    hp_lost_this_turn: :hp,
    block: :block,
    card_block_bonus: :block,
    energy: :energy,
    gold: :gold,
    strength: :strength,
    weak: :weak,
    vulnerable: :vulnerable,
    shivs: :count,
    miracles: :count,
    poison: :poison,
    hand_count: :count,
    orb_count: :count,
    lightning_count: :count,
    frost_count: :count,
    dark_count: :count,
    orb_type_count: :count,
    power_count: :count,
    draw_count: :count,
    discard_count: :count,
    exhaust_count: :count
  }
  @enforce_keys [:unit, :expression]
  defstruct [:unit, :expression]

  @type unit ::
          :damage
          | :hp
          | :block
          | :energy
          | :gold
          | :count
          | :strength
          | :weak
          | :vulnerable
          | :poison
          | :die_face
  @type t :: %__MODULE__{unit: unit(), expression: tuple()}

  def literal(unit, value) when unit in @units and is_integer(value) and value >= 0 do
    %__MODULE__{unit: unit, expression: {:literal, value}}
  end

  def resource(actor_id, resource)
      when is_target(actor_id) and
             is_map_key(@resource_units, resource) do
    %__MODULE__{
      unit: Map.fetch!(@resource_units, resource),
      expression: {:resource, actor_id, resource}
    }
  end

  @doc "Explicitly interprets a resource quantity as another unit (e.g. Block as damage)."
  def as(unit, %__MODULE__{} = quantity) when unit in @units do
    %__MODULE__{unit: unit, expression: {:as, quantity}}
  end

  def add(%__MODULE__{unit: unit} = left, %__MODULE__{unit: unit} = right) do
    %__MODULE__{unit: unit, expression: {:add, left, right}}
  end

  @doc "Subtracts quantities with the same unit and clamps the result to zero."
  def subtract(%__MODULE__{unit: unit} = left, %__MODULE__{unit: unit} = right),
    do: %__MODULE__{unit: unit, expression: {:subtract, left, right}}

  @doc "Scales a typed quantity by a runtime count without changing its unit or event count."
  def multiply(%__MODULE__{unit: unit} = quantity, %__MODULE__{unit: :count} = count),
    do: %__MODULE__{unit: unit, expression: {:multiply, quantity, count}}

  def scale(%__MODULE__{unit: unit} = quantity, factor) when is_integer(factor) and factor >= 0 do
    %__MODULE__{unit: unit, expression: {:scale, quantity, factor}}
  end

  def conditional(condition, %__MODULE__{unit: unit} = yes, %__MODULE__{unit: unit} = no)
      when is_struct(condition, Spire.Condition),
      do: %__MODULE__{unit: unit, expression: {:conditional, condition, yes, no}}

  def event_amount(unit) when unit in @units,
    do: %__MODULE__{unit: unit, expression: {:event_amount}}

  def turn_stat(actor, field) do
    unless Target.valid?(actor) and field in Spire.TurnStats.fields(),
      do: raise(ArgumentError, "invalid turn counter reference")

    %__MODULE__{unit: :count, expression: {:turn_stat, actor, field}}
  end

  def combat_stat(actor, field) do
    unless Target.valid?(actor) and field in Spire.CombatStats.fields(),
      do: raise(ArgumentError, "invalid combat resource reference")

    %__MODULE__{unit: Spire.CombatStats.unit(field), expression: {:combat_stat, actor, field}}
  end

  def shared(:player_count), do: %__MODULE__{unit: :count, expression: {:shared, :player_count}}

  def shared(:max_player_powers),
    do: %__MODULE__{unit: :count, expression: {:shared, :max_player_powers}}

  def shared(:die_face), do: %__MODULE__{unit: :die_face, expression: {:shared, :die_face}}

  def shared(:attacking_enemy_count),
    do: %__MODULE__{unit: :count, expression: {:shared, :attacking_enemy_count}}

  def shared(:living_enemy_count),
    do: %__MODULE__{unit: :count, expression: {:shared, :living_enemy_count}}

  def intended_hits(enemy) when is_target(enemy),
    do: %__MODULE__{unit: :count, expression: {:intended_hits, enemy}}

  def living_summons(enemy) when is_target(enemy),
    do: %__MODULE__{unit: :count, expression: {:living_summons, enemy}}

  def played_card(:retained_last_turn),
    do: %__MODULE__{unit: :count, expression: {:played_card, :retained_last_turn}}

  def played_card(:manual_play),
    do: %__MODULE__{unit: :count, expression: {:played_card, :manual_play}}

  def played_card(:x_energy),
    do: %__MODULE__{unit: :energy, expression: {:played_card, :x_energy}}

  def power(:stacks), do: %__MODULE__{unit: :count, expression: {:power, :stacks}}

  def card_bonus(owner, traits, unit, fixed_zero \\ false)
      when unit in [:damage, :block] and is_boolean(fixed_zero) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid card-bonus owner")

    %__MODULE__{
      unit: unit,
      expression: {:card_bonus, owner, CardFilter.validate_traits!(traits), fixed_zero}
    }
  end

  @doc "The typed value captured by the nearest enclosing Program.snapshot/2."
  def saved(unit) when unit in @units, do: %__MODULE__{unit: unit, expression: {:saved}}

  @doc "Number of copies selected by the enclosing card choice, including zero."
  def selection_count, do: %__MODULE__{unit: :count, expression: {:selection_count}}

  def bind_context(quantity, context), do: bind_play(quantity, context)

  def bind_play(
        %__MODULE__{expression: {:resource, owner, :card_block_bonus}},
        %{card_bonus_context: %{owner: owner, traits: traits}} = context
      ) do
    if Map.get(context, :defer_card_context, false),
      do: resource(owner, :card_block_bonus),
      else:
        card_bonus(owner, traits, :block, Map.get(context.card_bonus_context, :fixed_zero, false))
  end

  def bind_play(%__MODULE__{expression: {:selection_count}} = quantity, context) do
    case Map.fetch(context, :selection_count) do
      :error -> quantity
      {:ok, count} -> literal(:count, count)
    end
  end

  def bind_play(%__MODULE__{expression: {:saved}, unit: unit} = quantity, context) do
    case Map.fetch(context, :saved_quantity) do
      :error -> quantity
      {:ok, %__MODULE__{unit: ^unit} = saved} -> saved
      {:ok, _} -> raise ArgumentError, "snapshot quantity unit mismatch"
    end
  end

  def bind_play(%__MODULE__{expression: {:power, :stacks}}, context),
    do: literal(:count, Map.fetch!(context, :power_stacks))

  def bind_play(%__MODULE__{expression: {:conditional, condition, yes, no}}, context),
    do:
      conditional(
        Spire.Condition.bind_context(condition, context),
        bind_play(yes, context),
        bind_play(no, context)
      )

  def bind_play(%__MODULE__{expression: {:played_card, _}} = quantity, %{defer_card_context: true}),
      do: quantity

  def bind_play(%__MODULE__{expression: {:played_card, resource}, unit: unit}, context),
    do: literal(unit, Map.fetch!(context, resource))

  def bind_play(%__MODULE__{expression: {:as, quantity}, unit: unit}, context),
    do: as(unit, bind_play(quantity, context))

  def bind_play(%__MODULE__{expression: {:add, left, right}}, context),
    do: add(bind_play(left, context), bind_play(right, context))

  def bind_play(%__MODULE__{expression: {:subtract, left, right}}, context),
    do: subtract(bind_play(left, context), bind_play(right, context))

  def bind_play(%__MODULE__{expression: {:multiply, quantity, count}}, context),
    do: multiply(bind_play(quantity, context), bind_play(count, context))

  def bind_play(%__MODULE__{expression: {:scale, quantity, factor}}, context),
    do: scale(bind_play(quantity, context), factor)

  def bind_play(%__MODULE__{} = quantity, _context), do: quantity

  @doc "Snapshots the triggering quantity while leaving state resource reads live."
  def bind(
        %__MODULE__{unit: unit, expression: {:event_amount}},
        %__MODULE__{unit: unit} = amount
      ),
      do: amount

  def bind(%__MODULE__{expression: {:as, quantity}, unit: unit}, amount),
    do: as(unit, bind(quantity, amount))

  def bind(%__MODULE__{expression: {:conditional, condition, yes, no}}, amount),
    do: conditional(Spire.Condition.bind(condition, amount), bind(yes, amount), bind(no, amount))

  def bind(%__MODULE__{expression: {:add, left, right}}, amount),
    do: add(bind(left, amount), bind(right, amount))

  def bind(%__MODULE__{expression: {:subtract, left, right}}, amount),
    do: subtract(bind(left, amount), bind(right, amount))

  def bind(%__MODULE__{expression: {:multiply, quantity, count}}, amount),
    do: multiply(bind(quantity, amount), bind(count, amount))

  def bind(%__MODULE__{expression: {:scale, quantity, factor}}, amount),
    do: scale(bind(quantity, amount), factor)

  def bind(%__MODULE__{expression: {kind, _}} = quantity, _amount) when kind == :literal,
    do: quantity

  def bind(%__MODULE__{expression: {:card_count, _, _, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:card_bonus, _, _, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:resource, _, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:turn_stat, _, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:combat_stat, _, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:intended_hits, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:living_summons, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:shared, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:played_card, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:power, _}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:saved}} = quantity, _amount), do: quantity
  def bind(%__MODULE__{expression: {:selection_count}} = quantity, _amount), do: quantity

  def bind_targets(%__MODULE__{expression: {:card_count, owner, zone, filter}}, bindings),
    do: card_count(Target.bind(owner, bindings), zone, filter)

  def bind_targets(
        %__MODULE__{expression: {:card_bonus, owner, traits, fixed_zero}, unit: unit},
        bindings
      ),
      do: card_bonus(Target.bind(owner, bindings), traits, unit, fixed_zero)

  def bind_targets(%__MODULE__{expression: {:intended_hits, id}}, bindings),
    do: intended_hits(Target.bind(id, bindings))

  def bind_targets(%__MODULE__{expression: {:living_summons, id}}, bindings),
    do: living_summons(Target.bind(id, bindings))

  def bind_targets(%__MODULE__{expression: {:resource, id, name}}, bindings),
    do: resource(Target.bind(id, bindings), name)

  def bind_targets(%__MODULE__{expression: {:conditional, condition, yes, no}}, bindings),
    do:
      conditional(
        Spire.Condition.bind_targets(condition, bindings),
        bind_targets(yes, bindings),
        bind_targets(no, bindings)
      )

  def bind_targets(%__MODULE__{expression: {:turn_stat, id, name}}, bindings),
    do: turn_stat(Target.bind(id, bindings), name)

  def bind_targets(%__MODULE__{expression: {:combat_stat, id, name}}, bindings),
    do: combat_stat(Target.bind(id, bindings), name)

  def bind_targets(%__MODULE__{expression: {:as, quantity}, unit: unit}, bindings),
    do: as(unit, bind_targets(quantity, bindings))

  def bind_targets(%__MODULE__{expression: {:add, left, right}}, bindings),
    do: add(bind_targets(left, bindings), bind_targets(right, bindings))

  def bind_targets(%__MODULE__{expression: {:subtract, left, right}}, bindings),
    do: subtract(bind_targets(left, bindings), bind_targets(right, bindings))

  def bind_targets(%__MODULE__{expression: {:multiply, quantity, count}}, bindings),
    do: multiply(bind_targets(quantity, bindings), bind_targets(count, bindings))

  def bind_targets(%__MODULE__{expression: {:scale, quantity, factor}}, bindings),
    do: scale(bind_targets(quantity, bindings), factor)

  def bind_targets(%__MODULE__{} = quantity, _bindings), do: quantity

  @doc "Counts matching physical cards in a public zone; filtered evaluation requires a catalog."
  def card_count(owner, zone, %CardFilter{} = filter) do
    unless Target.valid?(owner) and zone in [:hand, :discard, :exhaust, :playing, :powers, :scry],
      do: raise(ArgumentError, "card counts require a valid owner and public zone")

    %__MODULE__{unit: :count, expression: {:card_count, owner, zone, filter}}
  end

  def evaluate(quantity, state, catalog),
    do: quantity |> bind_counts(state, catalog) |> evaluate(state)

  @doc false
  def bind_counts(%__MODULE__{expression: {:card_count, owner, zone, filter}}, state, catalog) do
    if filter != CardFilter.all([]) and not is_struct(catalog, Catalog),
      do: raise(ArgumentError, "filtered card counts require catalog context")

    count =
      state
      |> State.zones!(owner)
      |> Map.fetch!(zone)
      |> Enum.count(fn copy ->
        filter == CardFilter.all([]) or
          CardFilter.evaluate(filter, Catalog.card!(catalog, state, copy))
      end)

    literal(:count, count)
  end

  def bind_counts(%__MODULE__{} = quantity, state, catalog),
    do: %{quantity | expression: bind_counts(quantity.expression, state, catalog)}

  def bind_counts(%Spire.Condition{} = condition, state, catalog),
    do: %{condition | arguments: bind_counts(condition.arguments, state, catalog)}

  def bind_counts(tuple, state, catalog) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.map(&bind_counts(&1, state, catalog)) |> List.to_tuple()

  def bind_counts(list, state, catalog) when is_list(list),
    do: Enum.map(list, &bind_counts(&1, state, catalog))

  def bind_counts(value, _state, _catalog), do: value

  def evaluate(%__MODULE__{expression: {:card_count, _, _, _}} = quantity, state),
    do: evaluate(quantity, state, nil)

  def evaluate(%__MODULE__{expression: {:literal, value}}, %State{}), do: value

  def evaluate(%__MODULE__{expression: {:saved}}, %State{}),
    do: raise(ArgumentError, "saved quantity requires an enclosing snapshot")

  def evaluate(%__MODULE__{expression: {:selection_count}}, %State{}),
    do: raise(ArgumentError, "selection count requires an enclosing card choice")

  def evaluate(%__MODULE__{expression: {:conditional, condition, yes, no}}, state),
    do: evaluate(if(Spire.Condition.evaluate(condition, state), do: yes, else: no), state)

  def evaluate(%__MODULE__{expression: {:turn_stat, actor, field}}, state),
    do: state |> Spire.TurnStats.get(actor) |> Map.fetch!(field)

  def evaluate(%__MODULE__{expression: {:combat_stat, actor, field}}, state),
    do: state |> Spire.CombatStats.get(actor) |> Map.fetch!(field)

  def evaluate(%__MODULE__{expression: {:shared, :die_face}}, %State{die: %{face: face}})
      when face in 1..6, do: face

  def evaluate(%__MODULE__{expression: {:intended_hits, enemy}}, state),
    do: Spire.EnemyIntent.hit_count(state, enemy)

  def evaluate(%__MODULE__{expression: {:living_summons, enemy}}, state),
    do: Spire.Summon.living_count(state, enemy)

  def evaluate(%__MODULE__{expression: {:shared, :attacking_enemy_count}}, state),
    do: Spire.EnemyIntent.attacking_count(state)

  def evaluate(%__MODULE__{expression: {:shared, :player_count}}, %State{actors: actors}),
    do: Enum.count(actors, fn {_, actor} -> actor.role == :player end)

  def evaluate(%__MODULE__{expression: {:shared, :max_player_powers}}, state) do
    for {id, actor} <- state.actors, actor.role == :player, reduce: 0 do
      most -> max(most, length(Map.get(state.zones, id, %Spire.Zones{}).powers))
    end
  end

  def evaluate(%__MODULE__{expression: {:shared, :living_enemy_count}}, %State{actors: actors}),
    do: Enum.count(actors, fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)

  def evaluate(%__MODULE__{expression: {:resource, id, resource}}, state)
      when resource in [:hand_count, :draw_count, :discard_count, :exhaust_count, :power_count] do
    field =
      case resource do
        :hand_count -> :hand
        :power_count -> :powers
        :draw_count -> :draw
        :discard_count -> :discard
        :exhaust_count -> :exhaust
      end

    state |> State.zones!(id) |> Map.fetch!(field) |> length()
  end

  def evaluate(%__MODULE__{expression: {:resource, id, :card_block_bonus}}, state),
    do: Spire.Power.card_block_bonus(state, id)

  def evaluate(
        %__MODULE__{expression: {:card_bonus, owner, traits, fixed_zero}, unit: unit},
        state
      ),
      do: Spire.Power.card_bonus(state, owner, traits, unit, fixed_zero)

  def evaluate(%__MODULE__{expression: {:resource, id, :shivs}}, state),
    do: Spire.Shivs.count(state, id)

  def evaluate(%__MODULE__{expression: {:resource, id, :poison}}, state),
    do: Spire.Poison.count(state, id)

  def evaluate(%__MODULE__{expression: {:resource, id, resource}}, state)
      when resource in [:orb_count, :lightning_count, :frost_count, :dark_count, :orb_type_count] do
    orbs = State.actor!(state, id).orbs

    case resource do
      :orb_count -> length(orbs)
      :orb_type_count -> length(Enum.uniq(orbs))
      :dark_count -> Enum.count(orbs, &(&1 == :dark))
      :frost_count -> Enum.count(orbs, &(&1 == :frost))
      :lightning_count -> Enum.count(orbs, &(&1 == :lightning))
    end
  end

  def evaluate(%__MODULE__{expression: {:resource, id, resource}}, state),
    do: state |> State.actor!(id) |> Map.fetch!(resource)

  def evaluate(%__MODULE__{expression: {:as, quantity}}, state), do: evaluate(quantity, state)

  def evaluate(%__MODULE__{expression: {:add, left, right}}, state),
    do: evaluate(left, state) + evaluate(right, state)

  def evaluate(%__MODULE__{expression: {:subtract, left, right}}, state),
    do: max(0, evaluate(left, state) - evaluate(right, state))

  def evaluate(%__MODULE__{expression: {:multiply, quantity, count}}, state),
    do: evaluate(quantity, state) * evaluate(count, state)

  def evaluate(%__MODULE__{expression: {:scale, quantity, factor}}, state),
    do: evaluate(quantity, state) * factor

  @doc "Lossless structural model input; quantities stay numeric and retain their units."
  def mechanics(%__MODULE__{unit: unit, expression: expression}) do
    node =
      case expression do
        {:literal, value} ->
          %{op: :literal, value: value}

        {:conditional, condition, yes, no} ->
          %{
            op: :conditional,
            condition: Spire.Condition.mechanics(condition),
            yes: mechanics(yes),
            no: mechanics(no)
          }

        {:card_count, owner, zone, filter} ->
          %{
            op: :card_count,
            owner: Target.mechanics(owner),
            zone: zone,
            filter: CardFilter.mechanics(filter)
          }

        {:resource, id, resource} ->
          %{op: :resource, actor: Target.mechanics(id), resource: resource}

        {:card_bonus, owner, traits, fixed_zero} ->
          %{
            op: :card_bonus,
            owner: Target.mechanics(owner),
            traits: traits,
            fixed_zero: fixed_zero
          }

        {:turn_stat, id, field} ->
          %{op: :turn_stat, actor: Target.mechanics(id), field: field}

        {:combat_stat, id, field} ->
          %{op: :combat_stat, actor: Target.mechanics(id), field: field}

        {:as, quantity} ->
          %{op: :as, input: mechanics(quantity)}

        {:add, left, right} ->
          %{op: :add, left: mechanics(left), right: mechanics(right)}

        {:subtract, left, right} ->
          %{op: :subtract, floor: 0, left: mechanics(left), right: mechanics(right)}

        {:multiply, quantity, count} ->
          %{op: :multiply, input: mechanics(quantity), count: mechanics(count)}

        {:scale, quantity, factor} ->
          %{op: :scale, input: mechanics(quantity), factor: factor}

        {:event_amount} ->
          %{op: :event_amount}

        {:saved} ->
          %{op: :saved}

        {:selection_count} ->
          %{op: :selection_count}

        {:intended_hits, actor} ->
          %{op: :intended_hits, actor: Target.mechanics(actor)}

        {:living_summons, actor} ->
          %{op: :living_summons, actor: Target.mechanics(actor)}

        {:shared, resource} ->
          %{op: :shared, resource: resource}

        {:played_card, resource} ->
          %{op: :played_card, resource: resource}

        {:power, resource} ->
          %{op: :power, resource: resource}
      end

    Map.put(node, :unit, unit)
  end
end
