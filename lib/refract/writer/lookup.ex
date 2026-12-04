defmodule Refract.Writer.Lookup do
  @moduledoc """
  the writer for a path, by its extension: `Refract.CSV` for csv, the writers passed in for
  their own extensions (a writer passed in for csv takes it over)

      {:ok, Refract.CSV} = Refract.Writer.Lookup.for_path("out/bills.csv")
  """

  alias Refract.Source

  @spec for_path(Path.t(), [module()]) :: {:ok, module()} | {:error, {:unsupported, String.t()}}

  def for_path(path, writers \\ []) do
    extension = Source.extension(path)

    [Refract.CSV | writers]
    |> Map.new(&{&1.extension(), &1})
    |> Map.fetch(extension)
    |> found(extension)
  end

  defp found({:ok, writer}, _extension), do: {:ok, writer}
  defp found(:error, extension), do: {:error, {:unsupported, extension}}
end
