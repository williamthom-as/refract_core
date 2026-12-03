defmodule Refract.Validate.CheckTest do
  use ExUnit.Case, async: true

  @moduletag timeout: 5_000

  alias Refract.Table.Spec.Row
  alias Refract.Table.Spec.TypeRule
  alias Refract.Validate.Check

  require Refract.Table.Spec.TypeRule

  defmodule Even do
    @behaviour Refract.Validate.Validator

    @impl true
    def valid?(cell, _opts), do: rem(String.to_integer(cell), 2) == 0
  end

  defp rules do
    [
      {:required, "is required"},
      {:integer, "must be an integer"},
      {:number, "must be a number"},
      {{:number, [:currency]}, "must be a number (currency)"},
      {:date, "must be a date"},
      {{:date, [:dmy]}, "must be a date (dmy)"},
      {:datetime, "must be a datetime"},
      {{:datetime, [:iso]}, "must be a datetime (iso)"},
      {:boolean, "must be a boolean"},
      {~r/^A-/, "must match ~r/^A-/"},
      {{:min, 1}, "must be at least 1"},
      {{:max, Decimal.new("2.5")}, "must be at most 2.5"},
      {{:above, ~D[2024-01-01]}, "must be more than 2024-01-01"},
      {{:below, 10}, "must be less than 10"},
      {{:in, ["a", "b"]}, "must be one of a, b"},
      {{:even_length, &(rem(String.length(&1), 2) == 0)}, "fails even_length"},
      {Even, "fails Refract.Validate.CheckTest.Even"},
      {{Even, []}, "fails Refract.Validate.CheckTest.Even"}
    ]
  end

  describe "the rule vocabulary" do
    test "every rule is valid, describes itself and checks a cell" do
      for {rule, text} <- rules() do
        assert Check.validate!(rule) == :ok
        assert Check.describe(rule) == text
        assert is_boolean(Check.passes?(rule, "12"))
      end
    end

    test "an unknown rule raises" do
      assert_raise ArgumentError, "unknown validation rule {:between, 1, 2}", fn ->
        Check.validate!({:between, 1, 2})
      end
    end

    test "a bad bound raises" do
      assert_raise ArgumentError, ~r/unknown validation rule/, fn ->
        Check.validate!({:min, "1"})
      end
    end

    test "a type rule describes itself through Row" do
      for {rule, text} <- rules(), TypeRule.is_type_rule(rule) do
        assert Row.describe(rule) == text
      end
    end
  end
end
