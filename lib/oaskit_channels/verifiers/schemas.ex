defmodule OaskitChannels.Verifiers.Schemas do
  @moduledoc false
  use Spark.Dsl.Verifier

  alias OaskitChannels.SchemaChecks
  alias OaskitChannels.Verifiers.Entities

  @impl Spark.Dsl.Verifier
  def verify(dsl) do
    dsl
    |> SchemaChecks.problems()
    |> Enum.map(fn {entity, message} -> Entities.error(dsl, entity, message) end)
    |> Entities.result()
  end
end
