defmodule OaskitChannels.Channel do
  @moduledoc """
  A Phoenix channel whose events are declared with JSV schemas.

      defmodule MyAppWeb.RoomChannel do
        use OaskitChannels.Channel

        alias MyApp.Protocol

        channel do
          schema_namespace MyApp.Protocol
          schema_prefix "Room"
        end

        join :join_room, payload: Protocol.JoinRoom, replies: [ok: Protocol.Room, error: Protocol.Refused]

        plug MyAppWeb.RateLimit, per_second: 30

        operation :ping, payload: Protocol.Ping, replies: [ok: Protocol.Pong]
        operation :typing

        subscription :tick, payload: Protocol.Tick

        def join_room("room:" <> _id, %Protocol.JoinRoom{} = join, socket),
          do: {:ok, %Protocol.Room{name: join.name}, socket}

        def ping(%Protocol.Ping{t: t}, _context, socket),
          do: {:reply, {:ok, %Protocol.Pong{t: t, server_t: System.system_time(:millisecond)}}, socket}

        def typing(nil, _context, socket), do: {:noreply, socket}
      end

  `use OaskitChannels.Channel, opts` runs `use Phoenix.Channel` with the `:log_join`,
  `:log_handle_in`, `:hibernate_after` and `:shutdown` options. The DSL generates `join/3`,
  `handle_in/3` and `handle_out/3`; `handle_info/2` and `terminate/2` stay the module's own.

  Every inbound payload is validated and cast before its handler runs, after the plugs. An
  invalid payload is answered with `{:error, %OaskitChannels.ChannelError{}}` and an unknown
  event with `{:error, %OaskitChannels.ChannelError{reason: :unknown_event}}`.

  `push/2`, `broadcast/2`, `broadcast!/2`, `broadcast_from/2` and `broadcast_from!/2` are
  imported in place of Phoenix's: each takes the payload struct and sends it under the event of
  the subscription that declares its module. A payload no subscription declares raises
  `OaskitChannels.OutboundError`.

  With `config :oaskit_channels, validate_outbound: true`, replies are checked against their
  declarations, and every push and broadcast against its subscription, before it's sent. A
  mismatch raises `OaskitChannels.OutboundError`. Without it, none of these checks is compiled.
  A channel whose `channel` section names a `spec` is checked against that normalized spec, so
  its replies and subscriptions may `$ref` the spec's components.
  """

  use Spark.Dsl, default_extensions: [extensions: [OaskitChannels.Dsl]]

  alias OaskitChannels.Outbound

  @phoenix_options [:log_join, :log_handle_in, :hibernate_after, :shutdown]
  @outbound [:push, :broadcast, :broadcast!, :broadcast_from, :broadcast_from!]

  @doc false
  defmacro __using__(opts) do
    {phoenix_opts, dsl_opts} = Keyword.split(opts, @phoenix_options)

    quote do
      use Phoenix.Channel, unquote(phoenix_opts)

      import OaskitChannels.Channel, only: unquote([{:reply, 2} | Enum.map(@outbound, &{&1, 2})])
      import Phoenix.Channel, except: unquote([{:reply, 2} | Enum.map(@outbound, &{&1, 3})])

      unquote(super(dsl_opts))
    end
  end

  @doc """
  Refuses to compile: a reply sent after the handler returns goes through
  `OaskitChannels.reply/4`, which checks it as a returned reply is checked.
  """
  defmacro reply(_socket_ref, _reply) do
    raise CompileError,
      file: __CALLER__.file,
      line: __CALLER__.line,
      description:
        "a reply sent later goes through OaskitChannels.reply/4, which checks it against the event's declared replies as a returned reply is checked"
  end

  for function <- @outbound do
    @doc """
    `Phoenix.Channel.#{function}/3` of `payload`, under the event of the channel's subscription
    whose payload is `payload`'s module. Raises `OaskitChannels.OutboundError` when there's none,
    or, with `validate_outbound`, when `payload` doesn't match it.
    """
    @spec unquote(function)(Phoenix.Socket.t(), struct()) :: term()
    def unquote(function)(socket, payload),
      do:
        Phoenix.Channel.unquote(function)(
          socket,
          Outbound.event!(socket.channel, payload),
          payload
        )
  end
end
