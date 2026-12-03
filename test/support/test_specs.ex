defmodule Refract.TestSpecs do
  @moduledoc false

  alias Refract.Table

  def invoice_columns do
    %{
      "vendor" => ["vendor", "supplier"],
      "sku" => [names: ["sku", "product code"], type: :integer],
      "item" => ["item", "description"],
      "cost_per_kg" => ["cost/kg", "unit price"],
      "kg" => ["kg", "qty"],
      "total" => [names: ["line total", "amount"], type: :number]
    }
  end

  def invoice_spec(opts \\ []) do
    defaults = [
      header: [columns: invoice_columns(), required: ["sku", "total"], min_matches: 4],
      row: [match: %{"sku" => :typed, "total" => :typed}],
      stop: [:blank, {:contains, ~r/invoice total/i}],
      max_misses: 1
    ]

    Table.spec(Keyword.merge(defaults, opts))
  end
end
