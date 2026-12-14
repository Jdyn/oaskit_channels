defmodule OaskitChannels.Dsl do
  @moduledoc """
  The Spark extension behind `use OaskitChannels.Channel`.

  A `channel` section names the channel's components and the spec they may reference, and
  top-level `join`, `plug`, `operation` and `subscription` declarations describe its events. See
  `OaskitChannels.Channel`.
  """

  use Spark.Dsl.Extension,
    sections: [OaskitChannels.Dsl.Sections.channel(), OaskitChannels.Dsl.Sections.events()],
    transformers: [OaskitChannels.Transformers.DefineCallbacks],
    verifiers: [
      OaskitChannels.Verifiers.Join,
      OaskitChannels.Verifiers.Events,
      OaskitChannels.Verifiers.Handlers,
      OaskitChannels.Verifiers.Schemas
    ]

  alias OaskitChannels.Dsl.Join
  alias OaskitChannels.Dsl.Operation
  alias OaskitChannels.Dsl.Plug
  alias OaskitChannels.Dsl.Subscription

  @type replies :: [:ok | :error | {:ok | :error, module()}]
  @type entity :: Join.t() | Plug.t() | Operation.t() | Subscription.t()

  @doc false
  @spec path(entity() | :channel) :: [atom()]
  def path(:channel), do: [:channel]
  def path(%Join{}), do: [:join]
  def path(%Plug{module: module}), do: [:plug, module]
  def path(%Operation{event: event}), do: [:operation, event]
  def path(%Subscription{event: event}), do: [:subscription, event]
end
