defmodule Example.NewsChannel do
  @moduledoc false
  use OaskitChannels.Channel

  alias Example.Protocol

  channel do
    schema_namespace Protocol
    schema_prefix "News"
    spec(Example.ApiSpec)
  end

  join :join_news

  operation :latest, replies: [ok: Protocol.Story]
  operation :announce

  subscription :story, payload: Protocol.Story

  def join_news("news:" <> _desk, nil, socket), do: {:ok, socket}

  def latest(nil, _context, socket), do: {:reply, {:ok, socket.assigns.story}, socket}

  def announce(nil, _context, socket) do
    push(socket, socket.assigns.story)
    {:noreply, socket}
  end
end
