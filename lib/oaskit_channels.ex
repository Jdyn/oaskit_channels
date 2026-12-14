defmodule OaskitChannels do
  @moduledoc """
  Phoenix channels whose events are declared with JSV schemas.

  One declaration per event, in a channel that uses `OaskitChannels.Channel`, drives:

    * routing and plugs, with every inbound payload validated and cast to a struct
    * pushes and broadcasts that take the payload struct, whose module names its event
    * in dev and test, checks of every reply, push and broadcast, in the sender
    * the channel's OpenAPI components, through `OaskitChannels.Spec.merge!/2`
    * test helpers, in `OaskitChannels.Test`

  Channels are mounted on an `OaskitChannels.Socket`.
  """

  alias OaskitChannels.Outbound
  alias OaskitChannels.Root
  alias OaskitChannels.SchemaChecks
  alias OaskitChannels.Socket
  alias Phoenix.Socket.Broadcast

  @check_outbound Outbound.enabled?()

  @doc """
  `endpoint.broadcast/3` of `payload` to `topic`, under the event of the subscription whose
  payload is `payload`'s module, in the channel the endpoint routes `topic` to.

  Raises `OaskitChannels.OutboundError` when no `OaskitChannels.Socket` routes `topic` or its
  channel has no subscription for the payload's module. With `validate_outbound`, it also
  checks `payload` against that subscription first, and raises on a mismatch.
  """
  @spec broadcast(module(), String.t(), struct()) :: :ok | {:error, term()}
  def broadcast(endpoint, topic, payload),
    do: endpoint.broadcast(topic, Outbound.route!(endpoint, topic, payload), payload)

  @doc "Like `broadcast/3`, but `endpoint.broadcast!/3` raises if the broadcast fails."
  @spec broadcast!(module(), String.t(), struct()) :: :ok
  def broadcast!(endpoint, topic, payload),
    do: endpoint.broadcast!(topic, Outbound.route!(endpoint, topic, payload), payload)

  @doc """
  `endpoint.local_broadcast/3`, which reaches only this node's subscribers, after the same
  routing and check as `broadcast/3`.
  """
  @spec local_broadcast(module(), String.t(), struct()) :: :ok
  def local_broadcast(endpoint, topic, payload),
    do: endpoint.local_broadcast(topic, Outbound.route!(endpoint, topic, payload), payload)

  @doc """
  Like `local_broadcast/3`, and raises if the broadcast fails, as `broadcast!/3` does. Phoenix's
  local broadcast always returns `:ok`, so in practice only the routing and the check raise.
  """
  @spec local_broadcast!(module(), String.t(), struct()) :: :ok
  def local_broadcast!(endpoint, topic, payload),
    do: :ok = local_broadcast(endpoint, topic, payload)

  @doc """
  Pushes `payload` to the one channel process `pid` that joined `topic`, on this node or
  another, after the same routing and check as `broadcast/3`.

  The channel receives a `Phoenix.Socket.Broadcast` for its own topic, which Phoenix hands to
  the `handle_out/3` the DSL generates, and that pushes it to the client.
  """
  @spec push(module(), String.t(), pid(), struct()) :: :ok
  def push(endpoint, topic, pid, payload) when is_pid(pid) do
    event = Outbound.route!(endpoint, topic, payload)
    send(pid, %Broadcast{topic: topic, event: event, payload: payload})
    :ok
  end

  @doc """
  Replies `reply` to a message of `channel`'s `event` whose handler returned `{:noreply,
  socket}`, through `ref`, the message's `Phoenix.Channel.socket_ref/1`, from any process, such as
  a task the handler started.

  With `validate_outbound`, it first checks `reply` against the event's declared replies, as a
  reply a handler returns is checked, and raises `OaskitChannels.OutboundError` on a mismatch.
  """
  @spec reply(module(), String.t(), Phoenix.Channel.socket_ref(), Phoenix.Channel.reply()) :: :ok
  def reply(channel, event, ref, reply) do
    if @check_outbound, do: Outbound.check_reply!(channel, event, reply)
    Phoenix.Channel.reply(ref, reply)
  end

  @doc """
  Builds the root that casts the inbound payloads of every channel behind the endpoint's
  `OaskitChannels.Socket`s.

  Call it when the application starts, so the first message on each channel doesn't pay for
  the build, and an invalid schema fails the boot with `OaskitChannels.SchemaError`. The outbound
  checks of `validate_outbound` build their own root on first use, and never at boot, so a
  channel's `spec` isn't built here.
  """
  @spec warmup!(module()) :: :ok
  def warmup!(endpoint) do
    endpoint
    |> Socket.channels()
    |> Enum.each(fn channel ->
      SchemaChecks.check!(channel)
      Root.inbound(channel)
    end)
  end
end
