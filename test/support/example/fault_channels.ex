defmodule Example.Opaque do
  @moduledoc false
  defstruct [:t, :server_t]
end

defmodule Example.FaultyChannel do
  @moduledoc false
  use OaskitChannels.Channel

  alias Example.Protocol

  channel do
    schema_namespace Protocol
    schema_prefix "Faulty"
  end

  join :join_faulty

  operation :invalid_reply, replies: [ok: Protocol.Pong]
  operation :undeclared_reply
  operation :unencodable_reply, replies: [ok: Protocol.Pong]
  operation :async_reply, replies: [ok: Protocol.Pong]
  operation :checked_async_reply, replies: [ok: Protocol.Pong]
  operation :send_outgoing

  subscription :tick, payload: Protocol.Tick

  def join_faulty("faulty:invalid", nil, socket), do: {:ok, %{"unexpected" => true}, socket}
  def join_faulty("faulty:" <> _id, nil, socket), do: {:ok, socket}

  def invalid_reply(nil, _context, socket), do: {:reply, {:ok, %{t: "soon"}}, socket}

  def undeclared_reply(nil, _context, socket), do: {:reply, :ok, socket}

  def unencodable_reply(nil, _context, socket),
    do: {:reply, {:ok, %Example.Opaque{t: 1, server_t: 2}}, socket}

  def async_reply(nil, _context, socket) do
    socket |> socket_ref() |> Phoenix.Channel.reply({:ok, %{t: "soon"}})
    {:noreply, socket}
  end

  def checked_async_reply(nil, _context, socket) do
    OaskitChannels.reply(
      __MODULE__,
      "checked_async_reply",
      socket_ref(socket),
      {:ok, %{t: "soon"}}
    )

    {:noreply, socket}
  end

  def send_outgoing(nil, _context, %{assigns: %{outgoing: outgoing}} = socket) do
    deliver(socket, outgoing)
    {:noreply, socket}
  end

  defp deliver(socket, {:push, payload}), do: push(socket, payload)
  defp deliver(socket, {:broadcast, payload}), do: broadcast(socket, payload)

  defp deliver(socket, {:raw_push, event, payload}),
    do: Phoenix.Channel.push(socket, event, payload)
end

defmodule Example.LobbyChannel do
  @moduledoc false
  use OaskitChannels.Channel

  channel do
    schema_namespace Example.Protocol
    schema_prefix "Lobby"
  end

  join :join_lobby

  subscription :message, payload: Example.Protocol.Message

  def join_lobby("lobby", nil, socket), do: {:ok, socket}
end

defmodule Example.PlainChannel do
  @moduledoc false
  use Phoenix.Channel

  @impl Phoenix.Channel
  def join(_topic, _params, socket), do: {:ok, socket}
end
