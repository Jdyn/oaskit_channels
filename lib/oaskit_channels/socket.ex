defmodule OaskitChannels.Socket do
  @moduledoc """
  A `Phoenix.Socket` that records its channels, so the OpenAPI spec, `OaskitChannels.warmup!/1`
  and the outbound calls in `OaskitChannels` can find them.

      defmodule MyAppWeb.UserSocket do
        use OaskitChannels.Socket

        channel "room:*", MyAppWeb.RoomChannel
      end

  `use OaskitChannels.Socket, opts` runs `use Phoenix.Socket, opts`. Its `channel/3` records the
  channel and then calls `Phoenix.Socket.channel/3`, so routing is Phoenix's own. Every channel
  on such a socket must `use OaskitChannels.Channel`; that's checked when the channels are first
  listed, so the socket takes no compile-time dependency on them.
  """

  @doc false
  defmacro __using__(opts) do
    quote do
      use Phoenix.Socket, unquote(opts)

      import OaskitChannels.Socket, only: [channel: 2, channel: 3]
      import Phoenix.Socket, except: [channel: 2, channel: 3]

      Module.register_attribute(__MODULE__, :oaskit_channels, accumulate: true)

      @before_compile OaskitChannels.Socket
    end
  end

  @doc "Routes `topic_pattern` to `module`, as `Phoenix.Socket.channel/3` does, and records it."
  defmacro channel(topic_pattern, module, opts \\ []) do
    module = Macro.expand(module, %{__CALLER__ | function: {:channel, 3}})

    quote do
      @oaskit_channels {unquote(topic_pattern), unquote(module)}
      Phoenix.Socket.channel(unquote(topic_pattern), unquote(module), unquote(opts))
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    channels = env.module |> Module.get_attribute(:oaskit_channels) |> Enum.reverse()

    quote do
      @doc false
      def __oaskit_channels__, do: unquote(Macro.escape(channels))
    end
  end

  @doc """
  The channels routed by every `OaskitChannels.Socket` the endpoint mounts, without duplicates.

  Raises `ArgumentError` for a channel that doesn't `use OaskitChannels.Channel`.
  """
  @spec channels(module()) :: [module()]
  def channels(endpoint) do
    endpoint
    |> sockets()
    |> Enum.flat_map(fn socket ->
      Enum.map(socket.__oaskit_channels__(), &checked(&1, socket))
    end)
    |> Enum.uniq()
  end

  @doc "The channel that the endpoint's `OaskitChannels.Socket`s route `topic` to, or `nil`."
  @spec channel_for(module(), String.t()) :: module() | nil
  def channel_for(endpoint, topic) do
    endpoint
    |> sockets()
    |> Enum.find_value(fn socket ->
      case socket.__channel__(topic) do
        {channel, _opts} -> checked({topic, channel}, socket)
        nil -> nil
      end
    end)
  end

  defp sockets(endpoint) do
    for {_path, socket, _opts} <- endpoint.__sockets__(),
        Code.ensure_loaded?(socket),
        function_exported?(socket, :__oaskit_channels__, 0),
        uniq: true,
        do: socket
  end

  defp checked({_topic, channel}, socket) do
    if Spark.Dsl.is?(channel, OaskitChannels.Channel) do
      channel
    else
      raise ArgumentError,
            "#{inspect(channel)} is routed by #{inspect(socket)}, an OaskitChannels.Socket, but doesn't use OaskitChannels.Channel"
    end
  end
end
