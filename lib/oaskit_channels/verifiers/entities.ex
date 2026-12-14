defmodule OaskitChannels.Verifiers.Entities do
  @moduledoc false

  alias OaskitChannels.Dsl
  alias OaskitChannels.Info
  alias Spark.Error.DslError

  @spec error(map(), Dsl.entity() | :channel, String.t()) :: DslError.t()
  def error(dsl, entity, message) do
    DslError.exception(
      module: Info.module(dsl),
      message: message,
      path: Dsl.path(entity),
      location: location(entity)
    )
  end

  @spec result([DslError.t()]) :: :ok | {:error, [DslError.t()]}
  def result([]), do: :ok
  def result(errors), do: {:error, errors}

  defp location(:channel), do: nil
  defp location(entity), do: Spark.Dsl.Entity.anno(entity)
end
