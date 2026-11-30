defmodule Refract.Table.Cast do
  @moduledoc false

  import Refract.String.Utils, only: [blank?: 1]

  alias Refract.Parse
  alias Refract.Table.Spec.Row

  @spec row(Refract.row(), %{String.t() => Row.type()}) :: Refract.row()

  def row(row, types) when map_size(types) == 0, do: row

  def row(row, types),
    do: Enum.reduce(types, row, fn {column, type}, row -> column(row, column, type) end)

  @spec cell(Refract.cell(), Row.type()) :: Refract.cell()

  def cell(cell, type), do: cell |> blank?() |> cast_cell(cell, type)

  defp cast_cell(true, _cell, _type), do: nil
  defp cast_cell(false, cell, type), do: cell |> parsed(type) |> value(cell)

  defp column(row, column, type) when is_map_key(row, column),
    do: Map.update!(row, column, &cell(&1, type))

  defp column(row, _column, _type), do: row

  defp parsed(cell, :integer), do: Parse.integer(cell)
  defp parsed(cell, :number), do: Parse.number(cell)
  defp parsed(cell, {:number, [:currency]}), do: Parse.number(cell, currency: true)
  defp parsed(cell, :date), do: Parse.date(cell)
  defp parsed(cell, {:date, formats}), do: Parse.date(cell, formats: formats)
  defp parsed(cell, :datetime), do: Parse.datetime(cell, offset: :utc)

  defp parsed(cell, {:datetime, formats}),
    do: Parse.datetime(cell, offset: :utc, formats: formats)

  defp parsed(cell, :boolean), do: Parse.boolean(cell)

  defp value({:ok, value}, _cell), do: value
  defp value({:error, _reason}, cell), do: cell
end
