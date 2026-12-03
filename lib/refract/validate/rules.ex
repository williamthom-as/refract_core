defmodule Refract.Validate.Rules do
  @moduledoc false

  alias Refract.Table.Cast
  alias Refract.Table.Spec.Row
  alias Refract.Validate.Check

  import Refract.Table.Spec.TypeRule, only: [is_type_rule: 1]

  @type rule ::
          :required
          | Row.type()
          | Regex.t()
          | {:min | :max | :above | :below, number() | Decimal.t() | Date.t()}
          | {:in, [term()]}
          | {atom(), (Refract.cell() -> as_boolean(term()))}
          | module()
          | {module(), keyword()}

  @type row_rule :: {atom(), (Refract.row() -> as_boolean(term()))}

  @type document :: %{fields: %{String.t() => Refract.cell()}, rows: [Refract.row()]}

  @type document_rule :: {atom(), (document() -> as_boolean(term()))}

  @type t :: %__MODULE__{
          columns: %{String.t() => [rule()]},
          rows: [row_rule()],
          document: [document_rule()],
          unique: [[String.t()]]
        }

  defstruct columns: %{}, rows: [], document: [], unique: []

  @spec new!(keyword(), %{String.t() => term()}) :: t()

  def new!(opts, column_names) do
    opts = Keyword.validate!(opts, columns: %{}, rows: [], document: [], unique: [])

    columns = Keyword.fetch!(opts, :columns)
    rows = Keyword.fetch!(opts, :rows)
    document = Keyword.fetch!(opts, :document)
    unique = Keyword.fetch!(opts, :unique)

    validate_unique(unique, column_names)

    {columns, column_unique} = split_unique(columns)

    validate_columns(columns, column_names)

    Enum.each(rows, &validate_row_rule/1)
    Enum.each(document, &validate_document_rule/1)

    %__MODULE__{
      columns: columns,
      rows: rows,
      document: document,
      unique: column_unique ++ unique
    }
  end

  @spec refuse_types!([rule()] | term(), String.t(), String.t()) :: :ok

  def refuse_types!(rules, where, owner) when is_list(rules),
    do: Enum.each(rules, &refuse_type(&1, where, owner))

  def refuse_types!(_rules, _where, _owner), do: :ok

  @spec with_type([rule()] | term(), Row.type()) :: [rule()] | term()

  def with_type(rules, type) when is_list(rules) do
    {required, rest} = Enum.split_with(rules, &(&1 == :required))

    required ++ [type | Enum.map(rest, &typed_rule(&1, type))]
  end

  def with_type(rules, _type), do: rules

  defp typed_rule({:in, values}, type) when is_list(values),
    do: {:in, Enum.map(values, &Cast.cell(&1, type))}

  defp typed_rule(rule, _type), do: rule

  defp refuse_type(rule, where, owner) when is_type_rule(rule) do
    raise ArgumentError,
          "#{where}: #{Row.type_name(rule)} is a type, give the #{owner} a type"
  end

  defp refuse_type(_rule, _where, _owner), do: :ok

  @spec validate_rules!([rule()]) :: :ok

  def validate_rules!(rules) when is_list(rules), do: Enum.each(rules, &Check.validate!/1)

  def validate_rules!(rules) do
    raise ArgumentError, "rules must be a list, got: #{inspect(rules)}"
  end

  defp split_unique(columns) do
    {Map.new(columns, fn {column, rules} -> {column, without_unique(rules)} end),
     for({column, rules} <- columns, unique?(rules), do: [column])}
  end

  defp without_unique(rules) when is_list(rules), do: Enum.reject(rules, &(&1 == :unique))
  defp without_unique(rules), do: rules

  defp unique?(rules) when is_list(rules), do: :unique in rules
  defp unique?(_rules), do: false

  defp validate_unique(unique, column_names) when is_list(unique),
    do: Enum.each(unique, &validate_combination(&1, column_names))

  defp validate_unique(unique, _column_names), do: invalid_unique(unique)

  defp validate_combination([_first, _second | _rest] = columns, column_names) do
    if not Enum.all?(columns, &(is_binary(&1) and is_map_key(column_names, &1))) do
      invalid_unique(columns)
    end
  end

  defp validate_combination(columns, _column_names), do: invalid_unique(columns)

  defp invalid_unique(unique) do
    raise ArgumentError,
          "unique must be a list of combinations of two or more shape columns, got: " <>
            inspect(unique)
  end

  defp validate_columns(columns, column_names) do
    Enum.each(columns, fn {column, rules} ->
      validate_column(column, column_names)
      validate_rules!(rules)
    end)
  end

  defp validate_column(column, column_names) when is_map_key(column_names, column), do: :ok

  defp validate_column(column, _column_names) do
    raise ArgumentError, "validation rule for unknown column #{column}"
  end

  defp validate_row_rule({name, fun}) when is_atom(name) and is_function(fun, 1), do: :ok

  defp validate_row_rule(rule) do
    raise ArgumentError, "a row rule must be {name, fn row -> boolean end}, got: #{inspect(rule)}"
  end

  defp validate_document_rule({name, fun}) when is_atom(name) and is_function(fun, 1), do: :ok

  defp validate_document_rule(rule) do
    raise ArgumentError,
          "a document rule must be {name, fn document -> boolean end}, got: #{inspect(rule)}"
  end
end
