defmodule Refract.Validate do
  @moduledoc """
  validate a files content against its shapes `validation:` and `fields:` ruleset.

  - column rules per cell and row rules across a row, issues by line (raw file line num from
    `source/3`, the rows position from 1 in `rows/3`)
  - field rules on the values read around the table (can be found anywhere)
  - document rules over the field values and every table row together
  - unique values from column (or combinations of columns). can be limited to max_tracked
    uniques if the file is huge.
  - `passes?/2` checks one cell against one column rule, the same as validation (a blank cell
    passes every rule but `:required`)
  """

  alias Refract.Grid
  alias Refract.Shape
  alias Refract.Shape.Field
  alias Refract.Table.Locate
  alias Refract.Table.Report
  alias Refract.Validate.Check
  alias Refract.Validate.CrossRow
  alias Refract.Validate.Ctx
  alias Refract.Validate.Issue
  alias Refract.Validate.Result
  alias Refract.Validate.Rules
  alias Refract.Validate.Unique

  import Refract.ArgValidator, only: [validate_positive_integer!: 2]
  import Refract.Cell, only: [blank?: 1]
  import Refract.Validate.Issue, only: [shown: 2]

  @type opt ::
          {:values, boolean()}
          | {:identify_by, String.t() | [String.t()] | nil}
          | {:max_tracked, pos_integer()}

  @type tagged :: {:ok, Refract.row()} | {:invalid, Refract.row(), [Issue.t()]}

  @doc "the options validate takes besides the header search with defaults"
  @spec options() :: keyword()

  def options, do: [values: false, indexing: :lines, identify_by: nil, max_tracked: 1_000_000]

  @spec passes?(Rules.rule(), Refract.cell()) :: boolean()

  def passes?(rule, cell) do
    Check.validate!(rule)

    is_nil(first_failed([rule], cell))
  end

  @spec rows(Enumerable.t(), Shape.t() | module(), [opt()]) :: Enumerable.t(tagged())

  def rows(rows, shape, opts \\ []) do
    ctx = ctx!(shape, opts, Keyword.take(options(), [:values, :identify_by, :max_tracked]))

    rows
    |> Stream.map(&Refract.Table.typed_row(&1, ctx.spec.header.types))
    |> Stream.with_index(1)
    |> Stream.map(fn {row, line} -> {row, line, issues(row, line, ctx)} end)
    |> checked(ctx)
    |> Stream.map(fn {row, issues} -> mark_row(row, recorded(issues, row, ctx)) end)
  end

  @spec source(Enumerable.t(), Shape.t() | module(), keyword()) ::
          {:ok, Result.t()} | {:error, {:header_not_found, Locate.header_miss()}}

  def source(raw, shape, opts) do
    {header_opts, opts} = Keyword.split(opts, Keyword.keys(Locate.header_options()))

    with {:ok, missing, steps} <- steps(raw, ctx!(shape, opts, options()), header_opts) do
      {count, issues} =
        Enum.reduce(steps, {0, Enum.reverse(missing)}, fn {_row, issues}, {count, found} ->
          {count + 1, Enum.reverse(issues, found)}
        end)

      {:ok, result(count, Enum.reverse(issues))}
    end
  end

  @doc false
  @spec grid(Grid.t(), Shape.t() | module(), keyword()) ::
          {:ok, Result.t()} | {:error, {:header_not_found, Locate.header_miss()}}

  def grid(%Grid{height: height} = grid, shape, opts) do
    {header_opts, opts} =
      opts
      |> Keyword.put_new(:within, height)
      |> Keyword.split(Keyword.keys(Locate.header_options()))

    ctx = ctx!(shape, opts, options())

    with {:ok, missing, steps} <- grid |> Grid.rows_as_list() |> steps(ctx, header_opts) do
      {rows, issues} = Enum.unzip(steps)

      {:ok,
       result(length(rows), missing ++ List.flatten(issues))
       |> fields(Grid.located_fields(grid, shape), shape, ctx)
       |> document(rows, shape)}
    end
  end

  defp ctx!(shape, opts, defaults) do
    opts = Keyword.validate!(opts, defaults)
    max_tracked = Keyword.fetch!(opts, :max_tracked)

    validate_positive_integer!(max_tracked, :max_tracked)

    %Shape{spec: spec, validation: %Rules{columns: columns, rows: row_rules, unique: unique}} =
      Shape.resolve(shape)

    %Ctx{
      spec: spec,
      columns: Enum.sort(columns),
      row_rules: row_rules,
      checks: Enum.map(unique, &Unique.new(&1, max_tracked)),
      identify_by: opts |> Keyword.fetch!(:identify_by) |> identify_by(),
      indexing: Keyword.get(opts, :indexing),
      values: Keyword.fetch!(opts, :values)
    }
  end

  defp steps(raw, %Ctx{spec: spec, columns: columns, indexing: indexing} = ctx, header_opts) do
    with {:ok, header_row, positions, steps} <-
           Locate.body(raw, spec, [misses: :unlimited, indexing: indexing] ++ header_opts) do
      absent = Locate.absent(spec, positions)
      {missing, present} = Enum.split_with(columns, &missing?(&1, absent))
      ctx = %{ctx | columns: present}

      {:ok, Enum.map(missing, &missing_issue(&1, header_row)),
       steps
       |> Stream.map(fn {_kind, row, %Report.Line{row: line} = report} ->
         row = Map.merge(row, absent)

         {row, line, step_issues(row, report, ctx)}
       end)
       |> checked(ctx)
       |> Stream.map(fn {row, issues} -> {row, recorded(issues, row, ctx)} end)}
    end
  end

  defp checked(lines, %Ctx{checks: []}),
    do: Stream.map(lines, fn {row, _line, issues} -> {row, issues} end)

  defp checked(lines, %Ctx{checks: checks, values: values}),
    do: CrossRow.run(lines, checks, values)

  defp missing?({column, rules}, absent), do: is_map_key(absent, column) and :required in rules

  defp missing_issue({column, _rules}, header_row),
    do: %Issue{line: header_row, column: column, rule: :column_missing}

  defp result(count, issues), do: with_issues(%Result{rows: count}, issues)

  defp with_issues(result, issues), do: %{result | issues: issues, valid: issues == []}

  defp document(%Result{issues: issues, fields: fields} = result, rows, shape) do
    %Shape{validation: %Rules{document: rules}} = Shape.resolve(shape)

    document = %{fields: fields, rows: rows}

    issues =
      issues ++ for {name, fun} <- rules, not Check.holds?(fun, document), do: %Issue{rule: name}

    with_issues(result, issues)
  end

  defp fields(%Result{issues: issues} = result, located, shape, %Ctx{values: values}) do
    %Shape{fields: fields} = Shape.resolve(shape)

    field_issues =
      for {name, %Field{rules: rules}} <- Enum.sort(fields),
          {cell, line} = Map.fetch!(located, name),
          rule = first_failed(rules, cell),
          do: %Issue{line: line, field: name, rule: rule_name(rule), value: shown(values, cell)}

    %{
      with_issues(result, field_issues ++ issues)
      | fields: Map.new(located, fn {name, {cell, _line}} -> {name, cell} end)
    }
  end

  defp step_issues(row, %Report.Line{row: line, columns: recognised}, %Ctx{values: values} = ctx) do
    validation = column_issues(row, line, ctx)
    covered = Enum.map(validation, & &1.column)

    recognition =
      for {column, %Report.Column{passed: false, rule: rule}} <- recognised,
          column not in covered,
          do: %Issue{
            line: line,
            column: column,
            rule: {:recognition, rule_name(rule)},
            value: shown(values, Map.get(row, column))
          }

    Enum.sort_by(validation ++ recognition, & &1.column) ++ row_issues(row, line, ctx)
  end

  defp identify_by(nil), do: nil
  defp identify_by(column) when is_binary(column), do: [column]

  defp identify_by([_column | _rest] = columns) do
    if Enum.all?(columns, &is_binary/1), do: columns, else: invalid_identify_by(columns)
  end

  defp identify_by(identify_by), do: invalid_identify_by(identify_by)

  defp invalid_identify_by(identify_by) do
    raise ArgumentError,
          "identify_by must be a column name or a list of them, got: #{inspect(identify_by)}"
  end

  defp recorded(issues, _row, %Ctx{identify_by: nil}), do: issues

  defp recorded(issues, row, %Ctx{identify_by: identify_by}) do
    record = Map.new(identify_by, &{&1, Map.get(row, &1)})

    Enum.map(issues, &%{&1 | record: record})
  end

  defp mark_row(row, []), do: {:ok, row}
  defp mark_row(row, issues), do: {:invalid, row, issues}

  defp issues(row, line, ctx), do: column_issues(row, line, ctx) ++ row_issues(row, line, ctx)

  defp column_issues(row, line, %Ctx{columns: columns, values: values}) do
    for {column, rules} <- columns,
        cell <- [Map.get(row, column)],
        rule = first_failed(rules, cell),
        do: %Issue{line: line, column: column, rule: rule_name(rule), value: shown(values, cell)}
  end

  defp row_issues(row, line, %Ctx{row_rules: row_rules}) do
    for {name, fun} <- row_rules,
        not Check.holds?(fun, row),
        do: %Issue{line: line, column: nil, rule: name}
  end

  defp first_failed(rules, cell), do: cell |> blank?() |> first_failed(rules, cell)

  defp first_failed(true, rules, _cell), do: if(:required in rules, do: :required)
  defp first_failed(false, rules, cell), do: Enum.find(rules, &(not Check.passes?(&1, cell)))

  defp rule_name({name, fun}) when is_atom(name) and is_function(fun, 1), do: name
  defp rule_name(rule), do: rule
end
