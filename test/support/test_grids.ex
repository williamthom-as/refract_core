defmodule Refract.TestGrids do
  @moduledoc false

  alias Refract.CSV

  def load!(source) do
    {:ok, grid} = CSV.load(source)

    grid
  end
end
