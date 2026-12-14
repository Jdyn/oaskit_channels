defmodule Example.RoomChannel do
  @moduledoc false
  use OaskitChannels.Channel

  alias Example.Protocol

  channel do
    schema_namespace Protocol
    schema_prefix "Room"
  end

  join :join_room,
    payload: Protocol.JoinRoom,
    replies: [ok: Protocol.Room, error: Protocol.Refused]

  plug Example.CountingPlug
  plug Example.HaltingPlug

  operation :new_msg, payload: Protocol.NewMessage, replies: [ok: Protocol.Message]
  operation :ping, payload: Protocol.Ping, replies: [ok: Protocol.Pong]
  operation :typing
  operation :leave, handler: {Example.RoomActions, :leave}

  subscription :message, payload: Protocol.Message
  subscription :tick, payload: Protocol.Tick

  def join_room("room:full", _join, _socket), do: {:error, %Protocol.Refused{reason: "full"}}

  def join_room("room:" <> _id, %Protocol.JoinRoom{name: name}, socket),
    do: {:ok, %Protocol.Room{name: name}, assign(socket, :name, name)}

  def new_msg(%Protocol.NewMessage{body: body}, _context, socket) do
    message = %Protocol.Message{body: body, author: %Protocol.Author{name: socket.assigns.name}}
    broadcast!(socket, message)
    {:reply, {:ok, message}, socket}
  end

  def ping(%Protocol.Ping{t: t}, _context, socket),
    do: {:reply, {:ok, %Protocol.Pong{t: t, server_t: System.system_time(:millisecond)}}, socket}

  def typing(nil, context, socket) do
    send(socket.transport_pid, {:typing, context})
    {:noreply, socket}
  end
end

defmodule Example.RoomActions do
  @moduledoc false

  def leave(nil, _context, socket), do: {:stop, :normal, socket}
end
