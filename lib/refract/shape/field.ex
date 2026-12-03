defmodule Refract.Shape.Field do
  @moduledoc false

  alias Refract.Grid.Lookup
  alias Refract.Table.Spec.Row
  alias Refract.Validate.Rules

  import Refract.Table.Spec.TypeRule, only: [is_type_rule: 1]

  @enforce_keys [:label, :at]

  defstruct [:label, :at, :type, take: :right, rules: []]

  @type t :: %__MODULE__{
          label: String.t() | Regex.t() | nil,
          at: String.t() | nil,
          type: Row.type() | nil,
          take: :right | :below,
          rules: [Rules.rule()]
        }

  @spec new!(keyword()) :: t()

  def new!(opts) do
    opts = Keyword.validate!(opts, label: nil, at: nil, take: :right, rules: [], type: nil)

    label = Keyword.fetch!(opts, :label)
    at = Keyword.fetch!(opts, :at)
    take = Keyword.fetch!(opts, :take)
    rules = Keyword.fetch!(opts, :rules)
    type = Keyword.fetch!(opts, :type)

    validate_find(label, at)
    validate_label(label)
    validate_at(at)
    Lookup.validate_take!(take)

    Rules.validate_rules!(rules)
    Rules.refuse_types!(rules, "field rule", "field")
    validate_type(type)

    %__MODULE__{label: label, at: at, type: type, take: take, rules: typed_rules(rules, type)}
  end

  defp validate_type(nil), do: :ok
  defp validate_type(type) when is_type_rule(type), do: Row.validate_type_rule!(type)

  defp validate_type(type) do
    raise ArgumentError, "a field type must be a type, got: #{inspect(type)}"
  end

  defp typed_rules(rules, nil), do: rules
  defp typed_rules(rules, type), do: Rules.with_type(rules, type)

  defp validate_find(nil, nil) do
    raise ArgumentError, "a field needs a label: or an at: to be found by"
  end

  defp validate_find(label, at) when label != nil and at != nil do
    raise ArgumentError, "a field is found by a label: or an at:, not both"
  end

  defp validate_find(_label, _at), do: :ok

  defp validate_label(nil), do: :ok
  defp validate_label(label), do: Lookup.validate_label!(label)

  defp validate_at(nil), do: :ok
  defp validate_at(at), do: Lookup.validate_ref!(at)
end
