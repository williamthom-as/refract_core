defmodule Refract.Table.Spec.Row do
  @moduledoc false

  import Refract.String.Utils, only: [text: 1]
  import Refract.Utils, only: [truthy?: 1]

  alias Refract.ArgValidator
  alias Refract.Parse
  alias Refract.Parse.Date, as: DateParser
  alias Refract.Table.Report

  @enforce_keys [:match, :min_score]

  defstruct [:match, :min_score]

  @type type ::
          :integer
          | :number
          | {:number, [:currency]}
          | :date
          | :datetime
          | {:date | :datetime, [DateParser.format()]}
          | :boolean

  @type rule ::
          type()
          | Regex.t()
          | {atom(), (Refract.cell() -> as_boolean(term()))}

  defguard is_type_rule(rule)
           when rule in [:integer, :number, :date, :datetime, :boolean] or
                  (is_tuple(rule) and tuple_size(rule) == 2 and
                     elem(rule, 0) in [:date, :datetime, :number] and is_list(elem(rule, 1)))

  @type rules :: %{String.t() => rule()}

  @type t :: %__MODULE__{
          match: rules(),
          min_score: number()
        }

  @spec new(keyword()) :: t()

  def new(opts) do
    opts = Keyword.validate!(opts, match: %{}, min_score: 1.0)

    match = Keyword.fetch!(opts, :match)
    min_score = Keyword.fetch!(opts, :min_score)

    ArgValidator.validate_fraction!(min_score, :min_score)
    validate_rules(match)

    %__MODULE__{
      match: match,
      min_score: min_score
    }
  end

  defp validate_rules(rules) when is_map(rules) do
    Enum.each(rules, fn {column, rule} ->
      if not is_binary(column) do
        raise ArgumentError, "column names must be strings"
      end

      validate_rule(column, rule)
    end)
  end

  defp validate_rules(_), do: raise(ArgumentError, "match rules must be a map")

  defp validate_rule(_column, rule) when is_type_rule(rule), do: validate_type_rule!(rule)
  defp validate_rule(_column, %Regex{}), do: :ok
  defp validate_rule(_column, {name, fun}) when is_atom(name) and is_function(fun, 1), do: :ok

  defp validate_rule(column, fun) when is_function(fun) do
    raise ArgumentError,
          "a function rule must be named, {name, fn cell -> boolean end}, " <>
            "got: #{inspect(fun)} for column #{column}"
  end

  defp validate_rule(column, rule) do
    raise ArgumentError, "invalid rule for column #{column}: #{inspect(rule)}"
  end

  @spec validate_type_rule!(term()) :: :ok

  def validate_type_rule!({:number, options}), do: validate_number_options(options)
  def validate_type_rule!({_kind, formats}), do: DateParser.validate_formats!(formats)
  def validate_type_rule!(_rule), do: :ok

  defp validate_number_options([:currency]), do: :ok

  defp validate_number_options(options) do
    raise ArgumentError, "number options must be [:currency], got: #{inspect(options)}"
  end

  @spec type_name(type()) :: String.t()

  def type_name({kind, _options}), do: Atom.to_string(kind)
  def type_name(kind), do: Atom.to_string(kind)

  @spec describe(type()) :: String.t()

  def describe(:integer), do: "must be an integer"
  def describe({kind, options}), do: "#{describe(kind)} (#{Enum.join(options, ", ")})"
  def describe(kind), do: "must be a #{type_name(kind)}"

  @type miss :: %{score: float(), failed: [{String.t(), rule()}]}

  @spec matches(t(), Refract.row()) :: :ok | {:error, miss()}

  def matches(%__MODULE__{} = row_spec, row) do
    report = report(row_spec, row)

    if report.passed do
      :ok
    else
      [%Report.Rule{actual: score}] = report.rules

      {:error, %{score: score, failed: failed(report)}}
    end
  end

  defp failed(%Report.Line{columns: columns}) do
    for {column, %Report.Column{passed: false, rule: rule}} <- columns, do: {column, rule}
  end

  @spec passes?(rule(), Refract.cell()) :: boolean()

  def passes?(_, nil), do: false

  def passes?(:integer, value), do: match?({:ok, _}, Parse.integer(value))

  def passes?(:number, value), do: match?({:ok, _}, Parse.number(value))

  def passes?({:number, [:currency]}, value),
    do: match?({:ok, _}, Parse.number(value, currency: true))

  def passes?(:boolean, value), do: match?({:ok, _}, Parse.boolean(value))

  def passes?(:date, value), do: match?({:ok, _}, Parse.date(value))

  def passes?(:datetime, value), do: match?({:ok, _}, Parse.datetime(value, offset: :utc))

  def passes?({:date, formats}, value) when is_list(formats),
    do: match?({:ok, _}, Parse.date(value, formats: formats))

  def passes?({:datetime, formats}, value) when is_list(formats),
    do: match?({:ok, _}, Parse.datetime(value, offset: :utc, formats: formats))

  def passes?(%Regex{} = regex, value), do: Regex.match?(regex, text(value))

  def passes?({_name, fun}, value) when is_function(fun, 1), do: truthy?(fun.(value))

  def passes?(_, _), do: false

  @type report_opt :: {:values, boolean()}

  @type report :: Report.Line.t()

  @spec report(t(), Refract.row(), [report_opt()]) :: report()

  def report(row_spec, row, opts \\ [])

  def report(%__MODULE__{match: rules} = row_spec, row, opts) do
    opts = Keyword.validate!(opts, values: false)

    values = Keyword.fetch!(opts, :values)

    ArgValidator.validate_boolean!(values, :values)

    rules
    |> Map.filter(fn {column, _rule} -> Map.has_key?(row, column) end)
    |> line_report(row_spec, row, values)
  end

  defp line_report(rules, _row_spec, _row, _values) when map_size(rules) == 0,
    do: %Report.Line{check: :row, passed: true}

  defp line_report(rules, row_spec, row, values) do
    column_reports =
      Map.new(rules, fn {column, rule} ->
        {column, column_report(row, column, rule, values)}
      end)

    rules = [min_score_rule(row_spec, column_reports)]

    %Report.Line{
      check: :row,
      passed: Enum.all?(rules, & &1.passed),
      columns: column_reports,
      rules: rules
    }
  end

  defp column_report(row, column, rule, values) do
    value = Map.get(row, column)

    %Report.Column{
      passed: passes?(rule, value),
      rule: rule,
      cell: cell(value, values)
    }
  end

  defp cell(value, true), do: value

  defp cell(_value, false), do: nil

  defp min_score_rule(%__MODULE__{min_score: min_score}, column_reports) do
    passed = Enum.count(column_reports, fn {_column, column} -> column.passed end)
    score = passed / map_size(column_reports)

    Report.Rule.for_min_score(score >= min_score, min_score, score)
  end
end
