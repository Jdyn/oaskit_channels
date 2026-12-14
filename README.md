# OaskitChannels

Phoenix channels whose events are declared with [JSV](https://hexdocs.pm/jsv) schemas. One declaration per event drives routing, validation at the edge, the OpenAPI components a client is generated from, and the test helpers.

```elixir
defmodule MyAppWeb.RoomChannel do
  use OaskitChannels.Channel

  channel do
    schema_namespace MyApp.Protocol
    schema_prefix "Room"
  end

  join :join_room, payload: MyApp.Protocol.JoinRoom, replies: [ok: MyApp.Protocol.Room]
  operation :ping, payload: MyApp.Protocol.Ping, replies: [ok: MyApp.Protocol.Pong]
  subscription :tick, payload: MyApp.Protocol.Tick

  def join_room(_topic, join, socket), do: {:ok, %MyApp.Protocol.Room{name: join.name}, socket}
  def ping(%{t: t}, _context, socket), do: {:reply, {:ok, %MyApp.Protocol.Pong{t: t}}, socket}
end
```

## Installation

```elixir
{:oaskit_channels, github: "Jdyn/oaskit_channels"}
```

[`usage-rules.md`](usage-rules.md) covers declaring channels, sending, validation, the OpenAPI spec, sockets and tests.

## License

Apache-2.0
