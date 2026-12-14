defmodule Example.Socket do
  @moduledoc false
  use OaskitChannels.Socket

  channel "room:*", Example.RoomChannel

  @impl Phoenix.Socket
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl Phoenix.Socket
  def id(_socket), do: nil
end

defmodule Example.MisroutedSocket do
  @moduledoc false
  use OaskitChannels.Socket

  channel "plain:*", Example.PlainChannel

  @impl Phoenix.Socket
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl Phoenix.Socket
  def id(_socket), do: nil
end

defmodule Example.SharedSocket do
  @moduledoc false
  use OaskitChannels.Socket

  channel "room:*", Example.RoomChannel
  channel "lobby", Example.LobbyChannel

  @impl Phoenix.Socket
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl Phoenix.Socket
  def id(_socket), do: nil
end

defmodule Example.NewsSocket do
  @moduledoc false
  use OaskitChannels.Socket

  channel "news:*", Example.NewsChannel

  @impl Phoenix.Socket
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl Phoenix.Socket
  def id(_socket), do: nil
end
