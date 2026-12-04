defmodule Refract.TypedValuesTest do
  use ExUnit.Case, async: true

  @moduletag timeout: 5_000

  alias Refract.CSV
  alias Refract.Grid
  alias Refract.Shape
  alias Refract.Table
  alias Refract.Validate

  @columns %{
    "account" => ["account"],
    "qty" => [names: ["qty"], type: :integer],
    "amount" => [names: ["amount"], type: {:number, [:currency]}],
    "opened_on" => [names: ["opened on"], type: {:date, [:dmy]}],
    "seen_at" => [names: ["seen at"], type: :datetime],
    "active" => [names: ["active"], type: :boolean]
  }

  @header "account,qty,amount,opened on,seen at,active\n"

  defp spec(opts \\ []), do: Table.spec([header: [columns: @columns]] ++ opts)

  defp shape(validation \\ [], opts \\ []),
    do: Shape.new([name: "accounts", spec: spec(), validation: validation] ++ opts)

  defp rows(csv, spec \\ spec()) do
    assert {:ok, table} = CSV.locate({:string, @header <> csv}, spec)

    Enum.to_list(table.rows)
  end

  defp issues(csv, shape) do
    assert {:ok, result} = CSV.validate({:string, @header <> csv}, shape, values: true)

    Enum.map(result.issues, &{&1.line, &1.column, &1.rule, &1.value})
  end

  describe "reading" do
    test "typed columns hold values, untyped columns text" do
      assert rows("A-1,2,\"$1,250.00\",31/01/2024,2026-10-01T09:30:00Z,yes\n") == [
               %{
                 "account" => "A-1",
                 "qty" => 2,
                 "amount" => Decimal.new("1250.00"),
                 "opened_on" => ~D[2024-01-31],
                 "seen_at" => ~N[2026-10-01 09:30:00],
                 "active" => true
               }
             ]
    end

    test "a blank typed cell is nil" do
      assert [row] = rows("A-1,,,,,\n")

      assert row == %{
               "account" => "A-1",
               "qty" => nil,
               "amount" => nil,
               "opened_on" => nil,
               "seen_at" => nil,
               "active" => nil
             }
    end

    test "a cell that breaks its type stays as its text, the rows after it are kept" do
      assert [first, second] =
               rows("A-1,x,n/a,31/02/2024,later,maybe\nA-2,3,4.00,01/02/2024,,no\n")

      assert first == %{
               "account" => "A-1",
               "qty" => "x",
               "amount" => "n/a",
               "opened_on" => "31/02/2024",
               "seen_at" => "later",
               "active" => "maybe"
             }

      assert %{"qty" => 3, "amount" => amount, "active" => false} = second
      assert Decimal.eq?(amount, 4)
    end

    test "native cells take their type" do
      grid =
        Grid.new([
          ["account", "qty", "amount", "opened on", "seen at", "active"],
          ["A-1", Decimal.new("2"), 1250.5, ~D[2024-01-31], ~N[2026-10-01 09:30:00], true]
        ])

      assert {:ok, table} = Grid.locate(grid, spec())

      assert [
               %{
                 "qty" => 2,
                 "amount" => %Decimal{} = amount,
                 "opened_on" => ~D[2024-01-31],
                 "seen_at" => ~N[2026-10-01 09:30:00],
                 "active" => true
               }
             ] = Enum.to_list(table.rows)

      assert Decimal.eq?(amount, Decimal.new("1250.5"))
    end

    test "typed rows are recognised as before" do
      spec = spec(row: [match: %{"qty" => :typed, "opened_on" => :typed}])

      assert [%{"qty" => 1}, %{"qty" => 2}] =
               rows("A-1,1,1.00,01/01/2024,,\nA-2,2,2.00,02/01/2024,,\nTotal,,,,,\n", spec)

      shape = Shape.new(name: "accounts", spec: spec)
      source = {:string, @header <> "A-1,1,1.00,01/01/2024,,\n"}

      assert {:ok, %{verdict: :match}} = CSV.classify(source, [shape])
    end
  end

  describe "rules on values" do
    test "a date bound compares dates, whatever the format" do
      shape = shape(columns: %{"opened_on" => [{:min, ~D[2024-01-01]}]})

      assert issues("A-1,1,1.00,31/01/2024,,\nA-2,1,1.00,31/12/2023,,\n", shape) == [
               {3, "opened_on", {:min, ~D[2024-01-01]}, ~D[2023-12-31]}
             ]
    end

    test "a number bound compares numbers, currency read" do
      shape = shape(columns: %{"amount" => [{:max, 1_000}]})

      assert [{3, "amount", {:max, 1_000}, amount}] =
               issues("A-1,1,$999.99,,,\nA-2,1,\"$1,250.00\",,,\n", shape)

      assert Decimal.eq?(amount, Decimal.new("1250.00"))
    end

    test "in compares values on a typed column" do
      shape = shape(columns: %{"amount" => [{:in, [1, "2.50"]}], "qty" => [{:in, [1, 2]}]})

      assert issues("A-1,1,1.00,,,\nA-2,2,$2.5,,,\nA-3,3,3,,,\n", shape) == [
               {4, "amount", {:in, [Decimal.new(1), Decimal.new("2.50")]}, Decimal.new("3")},
               {4, "qty", {:in, [1, 2]}, 3}
             ]
    end

    test "in compares text on an untyped column" do
      shape = shape(columns: %{"account" => [{:in, ["A-1"]}]})

      assert issues("A-1,,,,,\na-1,,,,,\n", shape) == [{3, "account", {:in, ["A-1"]}, "a-1"}]
    end

    test "unique compares values" do
      shape = shape(columns: %{"amount" => [:unique]})

      assert [{3, "amount", :unique, _value}] = issues("A-1,,1.0,,,\nA-2,,1.00,,,\n", shape)
    end

    test "row rules and document rules get values" do
      test = self()

      shape =
        shape(
          rows: [{:seen, &send(test, {:row, &1})}],
          document: [{:seen, &send(test, {:document, &1})}]
        )

      assert {:ok, _result} = CSV.validate({:string, @header <> "A-1,2,1.50,,,\n"}, shape)

      assert_received {:row, %{"qty" => 2, "amount" => %Decimal{}}}
      assert_received {:document, %{rows: [%{"qty" => 2}]}}
    end
  end

  describe "Validate.rows/3" do
    test "rows in a pipeline come back with values, a broken cell as its text" do
      rows = [
        %{
          "account" => "A-1",
          "qty" => "2",
          "amount" => "$3.00",
          "opened_on" => "",
          "seen_at" => "",
          "active" => "y"
        },
        %{
          "account" => "A-2",
          "qty" => "x",
          "amount" => "1",
          "opened_on" => "",
          "seen_at" => "",
          "active" => "n"
        }
      ]

      assert [{:ok, typed}, {:invalid, broken, [%{column: "qty", rule: :integer}]}] =
               rows |> Validate.rows(shape()) |> Enum.to_list()

      assert %{"qty" => 2, "opened_on" => nil, "active" => true} = typed
      assert Decimal.eq?(typed["amount"], 3)
      assert %{"qty" => "x", "active" => false} = broken
    end
  end

  describe "fields" do
    test "a field with a type holds its value" do
      shape =
        Shape.new(
          name: "invoice",
          spec: Table.spec(header: [columns: %{"sku" => ["sku"]}]),
          fields: %{
            "issued_on" => [label: "issued", type: {:date, [:dmy]}],
            "total" => [label: "total", type: {:number, [:currency]}],
            "note" => [label: "note"]
          }
        )

      source = {:string, "Issued,31/01/2024\nTotal,\"$1,250.00\"\nNote,paid\n,\nSKU\nA-1\n"}

      assert {:ok, %{fields: fields}} = CSV.validate(source, shape)
      assert %{"issued_on" => ~D[2024-01-31], "note" => "paid"} = fields
      assert Decimal.eq?(fields["total"], Decimal.new("1250.00"))
    end
  end

  describe "writing" do
    @tag :tmp_dir
    test "typed rows write their values", %{tmp_dir: dir} do
      path = Path.join(dir, "out.csv")
      [row] = rows("A-1,2,\"$1,250.00\",31/01/2024,,yes\n")

      assert :ok =
               CSV.write([row], path, header: ["account", "qty", "amount", "opened_on", "active"])

      assert File.read!(path) ==
               "account,qty,amount,opened_on,active\nA-1,2,1250.00,2024-01-31,true\n"
    end
  end
end
