defmodule Refract.Table.Spec.TypeRule do
  @moduledoc false

  defguard is_type_rule(rule)
           when rule in [:integer, :number, :date, :datetime, :boolean] or
                  (is_tuple(rule) and tuple_size(rule) == 2 and
                     elem(rule, 0) in [:date, :datetime, :number] and is_list(elem(rule, 1)))
end
