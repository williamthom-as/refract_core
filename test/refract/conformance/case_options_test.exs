defmodule Refract.Conformance.CaseOptionsTest do
  use ExUnit.Case, async: true

  @moduletag timeout: 5_000

  defp expand_using(macro_module, opts) do
    env = %{__ENV__ | requires: [macro_module | __ENV__.requires]}

    Macro.expand_once(quote(do: unquote(macro_module).__using__(unquote(opts))), env)
  end

  test "WriterCase refuses an unknown option" do
    assert_raise ArgumentError, ~r/unknown keys \[:raed\]/, fn ->
      expand_using(Refract.Test.WriterCase, writer: Writer, read: nil, raed: nil)
    end
  end

  test "EngineCase refuses an unknown option" do
    assert_raise ArgumentError, ~r/unknown keys \[:engnie\]/, fn ->
      expand_using(Refract.Test.EngineCase, engine: Engine, engnie: Engine)
    end
  end
end
