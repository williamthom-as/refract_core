defmodule Refract.TestIssues do
  @moduledoc false

  alias Refract.Validate.Issue

  def describe_issue(fields), do: Issue.describe(struct!(Issue, fields))
end
