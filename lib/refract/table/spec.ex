defmodule Refract.Table.Spec do
  @moduledoc false

  alias Refract.ArgValidator
  alias Refract.Table.Spec.Header
  alias Refract.Table.Spec.Row
  alias Refract.Table.Spec.Stop

  import Refract.Table.Spec.TypeRule, only: [is_type_rule: 1]

  @enforce_keys [:header, :row, :stop, :max_misses]

  defstruct [:header, :row, :stop, :max_misses]

  @type t :: %__MODULE__{
          header: Header.t(),
          row: Row.t(),
          stop: Stop.t(),
          max_misses: non_neg_integer()
        }

  @spec new(keyword()) :: t()

  def new(opts) do
    opts = Keyword.validate!(opts, [:header, row: [], stop: [], max_misses: 0])

    header = opts |> Keyword.fetch(:header) |> header()
    row = opts |> Keyword.fetch!(:row) |> typed_row(header.types) |> Row.new()

    validate_row_rules(row.match, header.columns)

    stop = Stop.new(Keyword.fetch!(opts, :stop))
    max_misses = Keyword.fetch!(opts, :max_misses)

    ArgValidator.validate_non_negative_integer!(max_misses, :max_misses)

    %__MODULE__{
      header: header,
      row: row,
      stop: stop,
      max_misses: max_misses
    }
  end

  defp typed_row(row_opts, types) when is_list(row_opts),
    do: Keyword.replace_lazy(row_opts, :match, &typed_match(&1, types))

  defp typed_row(row_opts, _types), do: row_opts

  defp typed_match(match, types) when is_map(match), do: Map.new(match, &typed_rule(&1, types))
  defp typed_match(match, _types), do: match

  defp typed_rule({column, :typed}, types),
    do: {column, types |> Map.fetch(column) |> column_type(column)}

  defp typed_rule({column, rule}, _types) when is_type_rule(rule) do
    raise ArgumentError,
          "row rule #{column}: #{Row.type_name(rule)} is a type, " <>
            "give the column a type and match it with typed"
  end

  defp typed_rule(rule, _types), do: rule

  defp column_type({:ok, type}, _column), do: type

  defp column_type(:error, column) do
    raise ArgumentError, "#{column} has no type to match"
  end

  defp header({:ok, header_opts}), do: Header.new(header_opts)
  defp header(:error), do: raise(ArgumentError, "header is required")

  defp validate_row_rules(rules, columns) do
    Enum.each(rules, fn {column, _rule} ->
      if not Map.has_key?(columns, column) do
        raise ArgumentError, "row rule for unknown column #{column}"
      end
    end)
  end
end
