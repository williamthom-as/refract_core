defmodule Refract.ColumnTypesTest do
  use ExUnit.Case, async: true

  @moduletag timeout: 5_000

  alias Refract.CSV
  alias Refract.Shape
  alias Refract.Table
  alias Refract.TestValidators.ABN

  @types [
    :integer,
    :number,
    {:number, [:currency]},
    :date,
    {:date, [:dmy]},
    :datetime,
    {:datetime, [:dmy]},
    :boolean
  ]

  defp spec(columns, opts \\ []), do: Table.spec([header: [columns: columns]] ++ opts)

  defp shape(columns, opts \\ []) do
    {spec_opts, shape_opts} = Keyword.split(opts, [:row])

    Shape.new([name: "accounts", spec: spec(columns, spec_opts)] ++ shape_opts)
  end

  defp typed(names, type), do: [names: names, type: type]

  defp issues(csv, shape) do
    assert {:ok, result} = CSV.validate({:string, csv}, shape, values: true)

    Enum.map(result.issues, &{&1.line, &1.column, &1.rule})
  end

  defp from_map(columns, extra \\ %{}),
    do:
      Shape.from_map(
        Map.merge(%{"name" => "accounts", "header" => %{"columns" => columns}}, extra)
      )

  describe "a column with a type" do
    test "the long form keeps its names and records its type" do
      spec = spec(%{"amount" => typed(["amount", "total"], :number), "status" => ["status"]})

      assert spec.header.columns["amount"] == ["amount", "total"]
      assert spec.header.columns["status"] == ["status"]
      assert spec.header.types == %{"amount" => :number}
    end

    test "the short form has no type and finds its column by any name" do
      spec = spec(%{"amount" => ["amount", "total"]})

      assert spec.header.types == %{}
      assert {:ok, table} = CSV.locate({:string, "total\n5\n"}, spec)
      assert Map.keys(table.columns) == ["amount"]
    end

    test "a typed column finds its column by any name" do
      spec = spec(%{"amount" => typed(["amount", "total"], :number)})

      assert {:ok, table} = CSV.locate({:string, "total\n5\n"}, spec)
      assert Map.keys(table.columns) == ["amount"]
    end

    test "every type" do
      for type <- @types do
        assert spec(%{"amount" => typed(["amount"], type)}).header.types == %{"amount" => type}
      end
    end

    test "an unknown type raises naming the column" do
      for type <- [:text, "number", {:date, [:bogus]}, {:number, [:nope]}, {:date, []}] do
        assert_raise ArgumentError, ~r/amount/, fn ->
          spec(%{"amount" => typed(["amount"], type)})
        end
      end
    end

    test "the long form needs names and takes no other keys" do
      assert_raise ArgumentError, ~r/amount/, fn -> spec(%{"amount" => [type: :number]}) end

      assert_raise ArgumentError, ~r/amount/, fn ->
        spec(%{"amount" => [names: ["amount"], type: :number, kind: :money]})
      end
    end
  end

  describe "a type word outside the column" do
    test "in validation rules raises" do
      for type <- @types do
        assert_raise ArgumentError, ~r/is a type, give the column a type/, fn ->
          shape(%{"amount" => ["amount"]},
            validation: [columns: %{"amount" => [:required, type]}]
          )
        end
      end
    end

    test "in row match raises" do
      for type <- @types do
        assert_raise ArgumentError,
                     ~r/is a type, give the column a type and match it with typed/,
                     fn -> spec(%{"amount" => ["amount"]}, row: [match: %{"amount" => type}]) end
      end
    end

    test "in field rules raises" do
      for type <- @types do
        assert_raise ArgumentError, ~r/is a type, give the field a type/, fn ->
          shape(%{"amount" => ["amount"]},
            fields: %{"issued_on" => [label: "issued", rules: [type]]}
          )
        end
      end
    end

    test "Validate.passes?/2 still takes a type, one rule with no column" do
      assert Refract.Validate.passes?(:number, "1.50")
      refute Refract.Validate.passes?(:number, "abc")
    end
  end

  describe "the type in place, as if written there" do
    test "validation rules get the type after :required" do
      shape =
        shape(
          %{
            "qty" => typed(["qty"], :integer),
            "price" => typed(["price"], :number),
            "opened_on" => typed(["opened on"], {:date, [:dmy]})
          },
          validation: [columns: %{"qty" => [:required, {:min, 1}], "price" => [{:min, 0}]}]
        )

      assert shape.validation.columns["qty"] == [:required, :integer, {:min, 1}]
      assert shape.validation.columns["price"] == [:number, {:min, 0}]
      assert shape.validation.columns["opened_on"] == [{:date, [:dmy]}]
    end

    test "typed in row match is the column's type" do
      spec =
        spec(%{"cost" => typed(["cost"], {:number, [:currency]}), "account" => ["account"]},
          row: [match: %{"cost" => :typed, "account" => ~r/^\d{12}$/}]
        )

      assert spec.row.match["cost"] == {:number, [:currency]}
      assert Regex.source(spec.row.match["account"]) == "^\\d{12}$"
    end

    test "typed on a column with no type raises" do
      assert_raise ArgumentError, ~r/cost has no type to match/, fn ->
        spec(%{"cost" => ["cost"]}, row: [match: %{"cost" => :typed}])
      end
    end

    test "a field's type goes in its rules after :required" do
      shape =
        shape(%{"amount" => ["amount"]},
          fields: %{
            "issued_on" => [label: "issued", type: {:date, [:dmy]}, rules: [:required]],
            "total" => [label: "total", type: :number]
          }
        )

      assert shape.fields["issued_on"].rules == [:required, {:date, [:dmy]}]
      assert shape.fields["total"].rules == [:number]
    end
  end

  describe "validating a typed column" do
    test "a cell that breaks its type is invalid with no rule written" do
      shape = shape(%{"qty" => typed(["qty"], :integer), "note" => ["note"]})

      assert issues("qty,note\n2,a\nx,b\n,c\n", shape) == [{3, "qty", :integer}]
    end

    test "required comes first, a blank never fails its type" do
      shape =
        shape(%{"qty" => typed(["qty"], :integer), "note" => ["note"]},
          validation: [columns: %{"qty" => [:required]}]
        )

      assert issues("qty,note\n2,a\n,b\nx,c\n", shape) == [
               {3, "qty", :required},
               {4, "qty", :integer}
             ]
    end

    test "the type is checked before the other rules" do
      shape =
        shape(%{"amount" => typed(["amount"], :number)},
          validation: [columns: %{"amount" => [{:min, 0}]}]
        )

      assert issues("amount\nabc\n-1\n", shape) == [
               {2, "amount", :number},
               {3, "amount", {:min, 0}}
             ]
    end

    test "a number with currency takes a currency amount, a plain number does not" do
      shape =
        shape(%{
          "paid" => typed(["paid"], {:number, [:currency]}),
          "owed" => typed(["owed"], :number)
        })

      assert issues("paid,owed\n\"$1,250.00\",\"$1,250.00\"\n", shape) == [{2, "owed", :number}]
    end

    test "a boolean takes yes and no" do
      shape = shape(%{"active" => typed(["active"], :boolean)})

      assert issues("active\nYes\nno\nmaybe\n", shape) == [{4, "active", :boolean}]
    end
  end

  describe "recognising rows by type" do
    test "typed matches a line whose cell holds its type" do
      spec =
        spec(%{"sku" => ["sku"], "qty" => typed(["qty"], :integer)},
          row: [match: %{"qty" => :typed}]
        )

      assert {:ok, table} = CSV.locate({:string, "sku,qty\nA,1\nB,2\nTotal,n/a\nC,3\n"}, spec)
      assert length(Enum.to_list(table.rows)) == 2
    end
  end

  describe "yaml" do
    test "a column in the long form" do
      assert {:ok, shape} =
               from_map(%{
                 "account_no" => ["account no"],
                 "amount" => %{
                   "names" => ["amount", "total"],
                   "type" => %{"number" => ["currency"]}
                 },
                 "opened_on" => %{"names" => "opened on", "type" => %{"date" => ["dmy"]}},
                 "qty" => %{"names" => ["qty"], "type" => "integer"},
                 "active" => %{"names" => ["active"], "type" => "boolean"}
               })

      assert shape.spec.header.columns["amount"] == ["amount", "total"]
      assert shape.spec.header.columns["opened_on"] == ["opened on"]

      assert shape.spec.header.types == %{
               "amount" => {:number, [:currency]},
               "opened_on" => {:date, [:dmy]},
               "qty" => :integer,
               "active" => :boolean
             }
    end

    test "every type word" do
      for {word, type} <- [
            {"integer", :integer},
            {"number", :number},
            {"date", :date},
            {"datetime", :datetime},
            {"boolean", :boolean}
          ] do
        assert {:ok, shape} = from_map(%{"amount" => %{"names" => ["amount"], "type" => word}})
        assert shape.spec.header.types == %{"amount" => type}
      end
    end

    test "a bad type, an unknown key, no names" do
      for type <- ["text", %{"number" => ["nope"]}, %{"date" => ["bogus"]}, ["number"]] do
        assert from_map(%{"amount" => %{"names" => ["amount"], "type" => type}}) ==
                 {:error, {:invalid_value, {"header.columns.amount.type", type}}}
      end

      assert from_map(%{"amount" => %{"names" => ["amount"], "type" => "number", "kind" => "x"}}) ==
               {:error, {:unknown_key, "header.columns.amount.kind"}}

      assert from_map(%{"amount" => %{"type" => "number"}}) ==
               {:error, {:missing_key, "header.columns.amount.names"}}
    end

    test "a type word in validation, row match or field rules is misplaced" do
      columns = %{"amount" => ["amount"]}

      assert from_map(columns, %{
               "validation" => %{"columns" => %{"amount" => ["required", "number"]}}
             }) ==
               {:error, {:misplaced_type, {"validation.columns.amount", "number"}}}

      assert from_map(columns, %{
               "validation" => %{"columns" => %{"amount" => [%{"date" => ["dmy"]}]}}
             }) == {:error, {:misplaced_type, {"validation.columns.amount", "date"}}}

      assert from_map(columns, %{"row" => %{"match" => %{"amount" => "number"}}}) ==
               {:error, {:misplaced_type, {"row.match.amount", "number"}}}

      assert from_map(columns, %{
               "fields" => %{"issued_on" => %{"label" => "issued", "rules" => ["date"]}}
             }) == {:error, {:misplaced_type, {"fields.issued_on.rules", "date"}}}
    end

    test "typed in row match, type on a field" do
      assert {:ok, shape} =
               from_map(%{"cost" => %{"names" => ["cost"], "type" => "number"}}, %{
                 "row" => %{"match" => %{"cost" => "typed"}},
                 "fields" => %{
                   "issued_on" => %{
                     "label" => "issued",
                     "type" => %{"date" => ["dmy"]},
                     "rules" => ["required"]
                   }
                 }
               })

      assert shape.spec.row.match["cost"] == :number
      assert shape.fields["issued_on"].rules == [:required, {:date, [:dmy]}]
    end

    test "typed on a column with no type" do
      assert {:error, {:invalid_spec, message}} =
               from_map(%{"cost" => ["cost"]}, %{"row" => %{"match" => %{"cost" => "typed"}}})

      assert message =~ "cost has no type to match"
    end

    test "boolean and typed are built in names a validator cannot take" do
      for name <- ~w(boolean typed) do
        assert_raise ArgumentError, ~r/#{name}/, fn ->
          Shape.from_map(%{"name" => "accounts"}, validators: %{name => ABN})
        end
      end
    end

    test "a whole shape" do
      assert {:ok, shape} =
               Shape.from_map(%{
                 "name" => "bill",
                 "header" => %{
                   "columns" => %{
                     "account" => ["account", "acct no"],
                     "cost" => %{
                       "names" => ["cost", "amount"],
                       "type" => %{"number" => ["currency"]}
                     },
                     "usage_date" => %{"names" => ["usage date"], "type" => %{"date" => ["dmy"]}}
                   }
                 },
                 "row" => %{"match" => %{"account" => "/^\\d{12}$/", "cost" => "typed"}},
                 "validation" => %{
                   "columns" => %{
                     "account" => ["required"],
                     "cost" => ["required", %{"min" => 0}]
                   }
                 }
               })

      assert shape.spec.row.match["cost"] == {:number, [:currency]}
      assert shape.validation.columns["cost"] == [:required, {:number, [:currency]}, {:min, 0}]
      assert shape.validation.columns["usage_date"] == [{:date, [:dmy]}]

      assert issues("account,cost,usage date\n123456789012,\"$1,250.00\",31/01/2024\n", shape) ==
               []
    end
  end

  describe "issue text" do
    test "the new types read as the others do" do
      assert Refract.Validate.Issue.describe_rule(:boolean) == "must be a boolean"

      assert Refract.Validate.Issue.describe_rule({:number, [:currency]}) ==
               "must be a number (currency)"
    end
  end

  describe "describe_error/1" do
    test "a misplaced type says where it goes" do
      assert Shape.describe_error({:misplaced_type, {"validation.columns.amount", "number"}}) ==
               "validation.columns.amount: number is a type, give the column a type"

      assert Shape.describe_error({:misplaced_type, {"row.match.cost", "number"}}) ==
               "row.match.cost: number is a type, give the column a type and match it with typed"

      assert Shape.describe_error({:misplaced_type, {"fields.issued_on.rules", "date"}}) ==
               "fields.issued_on.rules: date is a type, give the field a type"
    end
  end
end
