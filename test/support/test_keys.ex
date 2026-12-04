defmodule Refract.TestKeys do
  @moduledoc false

  alias Refract.Privacy.Keyring

  def root_1, do: :binary.copy(<<1>>, 32)

  def root_2, do: :binary.copy(<<2>>, 32)

  def keyring(opts \\ []), do: Keyring.new!(Keyword.merge([keys: %{1 => root_1()}], opts))
end
