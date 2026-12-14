defmodule OaskitChannels.SchemaError do
  @moduledoc """
  Raised by `OaskitChannels.Spec.merge!/2` and `OaskitChannels.warmup!/1` when a channel's
  schemas break the rules its declarations are verified against at compile time.

  Schema modules aren't compile-time dependencies of their channels, so a schema edited after
  its channel compiled is only caught here.
  """
  defexception [:channel, :problems]

  @impl Exception
  def message(%__MODULE__{channel: channel, problems: problems}) do
    lines = Enum.map(problems, fn {entity, message} -> "  #{describe(entity)}: #{message}" end)
    Enum.join(["#{inspect(channel)} has invalid schemas:" | lines], "\n")
  end

  defp describe(entity) do
    [kind | names] = OaskitChannels.Dsl.path(entity)
    Enum.join([kind | Enum.map(names, &inspect/1)], " ")
  end
end
