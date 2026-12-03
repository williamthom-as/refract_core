defmodule Refract.Validate.Check do
  @moduledoc false

  alias Refract.Parse
  alias Refract.Table.Spec.Row
  alias Refract.Validate.Rules
  alias Refract.Validate.Validator

  import Refract.String.Utils, only: [blank?: 1, text: 1]
  import Refract.Table.Spec.TypeRule, only: [is_type_rule: 1]
  import Refract.Utils, only: [truthy?: 1]

  @bounds [:min, :max, :above, :below]

  @spec validate!(term()) :: :ok

  def validate!(:required), do: :ok
  def validate!(rule) when is_type_rule(rule), do: Row.validate_type_rule!(rule)
  def validate!(%Regex{}), do: :ok
  def validate!({bound, n}) when bound in @bounds and is_number(n), do: :ok
  def validate!({bound, %Decimal{}}) when bound in @bounds, do: :ok
  def validate!({bound, %Date{}}) when bound in @bounds, do: :ok
  def validate!({:in, values}) when is_list(values), do: :ok
  def validate!({name, fun}) when is_atom(name) and is_function(fun, 1), do: :ok

  def validate!(fun) when is_function(fun) do
    raise ArgumentError,
          "a function rule must be named, {name, fn cell -> boolean end}, got: #{inspect(fun)}"
  end

  def validate!({module, opts} = rule) when is_atom(module) and is_list(opts),
    do: validate_validator(Validator.validator?(module), Keyword.keyword?(opts), rule)

  def validate!(module) when is_atom(module),
    do: validate_validator(Validator.validator?(module), true, module)

  def validate!(rule) do
    raise ArgumentError, "unknown validation rule #{inspect(rule)}"
  end

  @spec passes?(Rules.rule(), Refract.cell()) :: boolean()

  def passes?(:required, cell), do: not blank?(cell)
  def passes?({:min, %Date{} = bound}, cell), do: date_compare(cell, bound) in [:eq, :gt]
  def passes?({:max, %Date{} = bound}, cell), do: date_compare(cell, bound) in [:eq, :lt]
  def passes?({:min, bound}, cell), do: number_compare(cell, bound) in [:eq, :gt]
  def passes?({:max, bound}, cell), do: number_compare(cell, bound) in [:eq, :lt]
  def passes?({:above, %Date{} = bound}, cell), do: date_compare(cell, bound) == :gt
  def passes?({:below, %Date{} = bound}, cell), do: date_compare(cell, bound) == :lt
  def passes?({:above, bound}, cell), do: number_compare(cell, bound) == :gt
  def passes?({:below, bound}, cell), do: number_compare(cell, bound) == :lt
  def passes?({:in, values}, cell), do: Enum.any?(values, &same_value?(&1, cell))
  def passes?(rule, cell) when is_type_rule(rule), do: Row.passes?(rule, cell)

  def passes?({name, fun}, cell) when is_atom(name) and is_function(fun, 1),
    do: holds?(fun, cell)

  def passes?({module, opts}, cell) when is_atom(module) and is_list(opts),
    do: holds?(&module.valid?(&1, opts), cell)

  def passes?(module, cell) when is_atom(module), do: holds?(&module.valid?(&1, []), cell)

  def passes?(rule, cell), do: Row.passes?(rule, cell)

  @spec describe(Rules.rule()) :: String.t()

  def describe(:required), do: "is required"
  def describe(rule) when is_type_rule(rule), do: Row.describe(rule)
  def describe(%Regex{} = regex), do: "must match #{inspect(regex)}"
  def describe({:min, bound}), do: "must be at least #{bound}"
  def describe({:max, bound}), do: "must be at most #{bound}"
  def describe({:above, bound}), do: "must be more than #{bound}"
  def describe({:below, bound}), do: "must be less than #{bound}"
  def describe({:in, values}), do: "must be one of #{Enum.join(values, ", ")}"
  def describe({name, _fun_or_opts}) when is_atom(name), do: describe(name)
  def describe(name) when is_atom(name), do: "fails #{name(name)}"

  @spec holds?((term() -> as_boolean(term())), term()) :: boolean()

  def holds?(fun, value) do
    truthy?(fun.(value))
  rescue
    _error -> false
  end

  defp validate_validator(true, true, _rule), do: :ok

  defp validate_validator(_validator, _keyword, rule) do
    raise ArgumentError,
          "unknown validation rule #{inspect(rule)}, a module rule must implement " <>
            "Refract.Validate.Validator and take a keyword list of options"
  end

  defp name(atom), do: atom |> inspect() |> String.trim_leading(":")

  defp same_value?(%Decimal{} = value, %Decimal{} = cell), do: Decimal.eq?(value, cell)
  defp same_value?(value, cell), do: text(value) == text(cell)

  defp number_compare(cell, bound),
    do: cell |> Parse.number(currency: true) |> compared(decimal(bound))

  defp date_compare(cell, bound), do: cell |> Parse.date() |> date_compared(bound)

  defp compared({:ok, value}, bound), do: Decimal.compare(value, bound)
  defp compared({:error, _reason}, _bound), do: :invalid

  defp date_compared({:ok, date}, bound), do: Date.compare(date, bound)
  defp date_compared({:error, _reason}, _bound), do: :invalid

  defp decimal(%Decimal{} = bound), do: bound
  defp decimal(bound) when is_integer(bound), do: Decimal.new(bound)
  defp decimal(bound) when is_float(bound), do: Decimal.from_float(bound)
end
