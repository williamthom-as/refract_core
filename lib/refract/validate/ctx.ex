defmodule Refract.Validate.Ctx do
  @moduledoc false

  alias Refract.Table.Spec
  alias Refract.Validate.Rules
  alias Refract.Validate.Unique

  @enforce_keys [:spec, :columns, :row_rules, :checks]

  defstruct [:spec, :columns, :row_rules, :checks, :identify_by, :indexing, values: false]

  @type t :: %__MODULE__{
          spec: Spec.t(),
          columns: [{String.t(), [Rules.rule()]}],
          row_rules: [Rules.row_rule()],
          checks: [Unique.t()],
          identify_by: [String.t()] | nil,
          indexing: :lines | :records | nil,
          values: boolean()
        }
end
