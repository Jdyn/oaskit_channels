defmodule OaskitChannels.Plug do
  @moduledoc """
  A step that runs for every inbound event, in declaration order, before validation.

  Plugs see the raw payload, unknown events included, but not the join. `{:cont, ...}` passes
  the socket, payload and context on; any other return halts the pipeline and is returned from
  `handle_in/3` as is. A `:reply` must match the event's declared replies.
  """

  @type opts :: term()

  @callback call(Phoenix.Socket.t(), payload :: map(), OaskitChannels.Context.t(), opts()) ::
              {:cont, Phoenix.Socket.t(), map(), OaskitChannels.Context.t()}
              | {:reply, Phoenix.Channel.reply(), Phoenix.Socket.t()}
              | {:noreply, Phoenix.Socket.t()}
              | {:stop, reason :: term(), Phoenix.Socket.t()}
              | {:stop, reason :: term(), Phoenix.Channel.reply(), Phoenix.Socket.t()}
end
