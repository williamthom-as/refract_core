defmodule Refract.Conformance.CaseOptionsTest do
  use ExUnit.Case, async: true

  @moduletag timeout: 5_000

  require Refract.Test.EngineCase
  require Refract.Test.WriterCase

  test "WriterCase refuses an unknown option" do
    assert_raise ArgumentError, ~r/unknown keys \[:raed\]/, fn ->
      Macro.expand_once(
        quote(do: Refract.Test.WriterCase.__using__(writer: Writer, read: nil, raed: nil)),
        __ENV__
      )
    end
  end

  test "EngineCase refuses an unknown option" do
    assert_raise ArgumentError, ~r/unknown keys \[:engnie\]/, fn ->
      Macro.expand_once(
        quote(do: Refract.Test.EngineCase.__using__(engine: Engine, engnie: Engine)),
        __ENV__
      )
    end
  end
end
