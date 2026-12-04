defmodule Refract.Table.ColumnNames do
  @moduledoc "row keys a header row has normalised to be valid/unique"

  import Refract.Cell, only: [header_cell: 1]

  @nil_col_prefix "col"

  @doc """
  Row keys for header row after undergoing a normalisation. all cells are trimmed and unquoted,
  any blank cells get named `col_<index>` (from 0) if any repeated names they get numbered from 2

      iex> Refract.Table.ColumnNames.from([" Customer ID ", "Name", "", "Balance", "Balance"])
      ["Customer ID", "Name", "col_2", "Balance", "Balance_2"]
  """
  @spec from([Refract.cell()]) :: [String.t()]

  def from(header) do
    cells = Enum.map(header, &header_cell/1)
    reserved = cells |> Enum.reject(&is_nil/1) |> MapSet.new()

    {names, _taken} =
      cells
      |> Enum.with_index()
      |> Enum.map_reduce(MapSet.new(), fn {cell, index}, taken ->
        name = cell |> cell_name(index) |> unique_name(taken, reserved)

        {name, MapSet.put(taken, name)}
      end)

    names
  end

  @doc """
  a raw row as a row map under those keys

      iex> Refract.Table.ColumnNames.to_row(["id", "name"], ["1", "alice"])
      %{"id" => "1", "name" => "alice"}
  """
  @spec to_row([String.t()], [Refract.cell()]) :: Refract.row()

  def to_row(names, raw_row) do
    names
    |> Enum.zip(raw_row)
    |> Map.new()
  end

  defp cell_name(nil, index), do: numbered_name(@nil_col_prefix, index)
  defp cell_name(cell, _index), do: cell

  defp unique_name(name, taken, reserved),
    do: taken |> MapSet.member?(name) |> unique_name(name, taken, reserved)

  defp unique_name(false, name, _taken, _reserved), do: name
  defp unique_name(true, name, taken, reserved), do: free_name(name, taken, reserved)

  defp free_name(name, taken, reserved) do
    2
    |> Stream.iterate(&(&1 + 1))
    |> Stream.map(&numbered_name(name, &1))
    |> Enum.find(&(not MapSet.member?(taken, &1) and not MapSet.member?(reserved, &1)))
  end

  defp numbered_name(name, number), do: "#{name}_#{number}"
end
