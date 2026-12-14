# Rules for working with oaskit_channels

Phoenix channels whose events are declared with JSV schemas. One declaration per event drives
routing, validation at the edge, the OpenAPI components the client is generated from, and the
test helpers.

## Declaring a channel

```elixir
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
  operation :leave, handler: {MyApp.Rooms, :leave}

  subscription :tick, payload: Protocol.Tick

  def join_room("room:" <> _id, %Protocol.JoinRoom{} = join, socket), do: {:ok, %Protocol.Room{name: join.name}, socket}
  def ping(%Protocol.Ping{t: t}, _context, socket), do: {:reply, {:ok, %Protocol.Pong{t: t}}, socket}
  def typing(nil, _context, socket), do: {:noreply, socket}
end
```

- The DSL generates `join/3`, `handle_in/3` and `handle_out/3`. Never define them yourself. `handle_info/2` and `terminate/2` stay yours; mark them `@impl true`.
- Exactly one `join`. Its handler is called as `handler(topic, payload, socket)` and returns Phoenix's join values. Its `replies` default to `[:ok]` and must include `ok`.
- An `operation`'s atom is the wire event. Its handler defaults to the public local function of that name, called as `handler(payload, context, socket)`, and returns Phoenix's `handle_in/3` values. Set `handler: {Module, :function}` for an event whose name isn't a valid function name or is a `Phoenix.Channel` callback.
- `replies` lists `ok` and `error` entries. A bare `:ok` or `:error` is a reply with an empty body; `ok: Schema` is a body of that schema. Every `error` may also be an `OaskitChannels.ChannelError`.
- An event without a payload leaves `payload` out: it accepts only `{}` and its handler gets `nil`. Never declare an empty-object schema instead.
- Event names never start with `phx_`.
- Reply from the handler's return value. A reply that can only come later, from a task the handler started, goes through `OaskitChannels.reply/4` after the handler returns `{:noreply, socket}`, which checks it as a returned reply is checked; a bare `Phoenix.Channel.reply/2` skips the checks.

## Sending

Every outbound call takes the payload struct, never an event name: the event is the subscription
whose `payload` is the struct's module.

```elixir
push(socket, %Protocol.Tick{at: at})
OaskitChannels.broadcast(MyAppWeb.Endpoint, "room:" <> id, %Protocol.Tick{at: at})
OaskitChannels.push(MyAppWeb.Endpoint, "room:" <> id, channel_pid, %Protocol.Tick{at: at})
```

- Inside a channel, `push/2`, `broadcast/2`, `broadcast!/2`, `broadcast_from/2` and `broadcast_from!/2` are imported in place of Phoenix's.
- From outside a channel, broadcast to its topic with `OaskitChannels.broadcast(MyAppWeb.Endpoint, topic, payload)` or `broadcast!/3`, not `Endpoint.broadcast/3`. To reach only this node's subscribers, use `OaskitChannels.local_broadcast/3` or `local_broadcast!/3`, not `Endpoint.local_broadcast/3`.
- From outside a channel, push to one channel process with `OaskitChannels.push(MyAppWeb.Endpoint, topic, pid, payload)`, where `pid` joined `topic`, on any node. Never `send/2` a channel a message for it to push: the payload would be checked in the channel, not where it was made.
- A subscription's payload is a `defschema` module, and no two subscriptions of a channel share one. Send a tuple as a field of one.
- A payload no subscription declares, or a topic no `OaskitChannels.Socket` routes, raises `OaskitChannels.OutboundError` in every environment.
- Never call `Phoenix.Channel.push/3`, `Phoenix.Channel.broadcast/3` or the endpoint's broadcasts directly: they skip the routing and the checks.

## Validation

- Every inbound payload is validated and cast to its `defschema` struct after the plugs and before the handler. An invalid payload gets `{:error, %OaskitChannels.ChannelError{reason: :invalid_payload}}`, with each error's JSON pointer and message; an unknown event gets `reason: :unknown_event`. Neither crashes the channel.
- Set `config :oaskit_channels, validate_outbound: true` in dev and test only. Replies and every push and broadcast are then checked against the declarations in the sender, before they're sent, and a mismatch raises `OaskitChannels.OutboundError` with the sender's stack trace. In prod the checks aren't compiled.

## Referencing the host spec

- A reply or subscription may reference a component of the OpenAPI spec the channel is merged into, such as a resource the HTTP API serves, with a raw `%{"$ref": "#/components/schemas/Name"}`. The channel then names that spec module in its section: `channel do ... spec MyAppWeb.ApiSpec end`. It takes no compile-time dependency on the spec.
- With `spec`, `validate_outbound` and the test assertions check replies, pushes and broadcasts against the normalized spec, so the references resolve. That root is built on the first check and never by `warmup!/1`.
- Inbound payloads never reference the spec: they're cast without it. The verifier rejects a reference reached from a join or operation payload, and any reference in a channel without `spec`.

## Plugs

- A plug implements `OaskitChannels.Plug`: `call(socket, payload, context, opts)`.
- Plugs run for every inbound event, unknown ones included, in declaration order, on the raw payload. They don't run for the join.
- `{:cont, socket, payload, context}` continues. `{:reply, ...}`, `{:noreply, ...}` and both `{:stop, ...}` forms halt, skipping validation and the handler. A plug's reply must match the event's declared replies.
- Pass data to the handler with `OaskitChannels.Context.assign/3`.

## Schemas and names

- Objects are JSV `defschema` modules. Every schema a channel reaches, including modules reached only by reference, lives under its `schema_namespace` or a namespace it shares.
- A component is named `schema_prefix` plus the module's path below the namespace: `MyApp.Protocol.Frame.Event` with prefix `Room` is `RoomFrameEvent`. A module reached by several channels must get the same name from each.
- A channel that reaches another channel's schemas takes a namespace above both and no prefix, so each schema keeps its name: with `schema_namespace MyApp.Protocol` and no `schema_prefix`, `MyApp.Protocol.Room.Frame` is `RoomFrame`, as the channel with namespace `MyApp.Protocol.Room` and prefix `Room` names it.
- Schemas several unrelated channels send, such as one chat's pushes on every channel that shows it, live in a namespace of their own that each of those channels shares: `shared_schemas MyApp.Chat.Payloads, prefix: "Chat"` in its `channel` section. Each is named `prefix` plus its path below that namespace, `MyApp.Chat.Payloads.Posted` is `ChatPosted`, by every channel that shares it, so the spec holds it once. A module under the channel's own `schema_namespace` takes the channel's name first. A fragment of the channel may declare it too, beside what it declares that reaches it.
- Titles are documentation only. JSV gives `defschema` modules named `Key`, `Ref`, `Root`, `Schema`, `Validator` or `Builder` the title `JSV.<Name>`; rename them or set `title`.
- A tuple is a plain module whose `json_schema/0` returns `OaskitChannels.Schema.tuple/1`, the only form in which the server and the generated tuple type agree on the length. Tuples aren't cast and aren't structs; use them for fields of outbound payloads.
- Never use `const` for acks or flags: it generates a runtime value in the client.

## Sockets, the spec and boot

- Mount channels on a socket that uses `OaskitChannels.Socket`. Mount it in every environment: a socket mounted only in dev makes the spec differ between environments.
- Merge the channels into the OpenAPI spec with `OaskitChannels.Spec.merge!(spec, MyAppWeb.Endpoint)` in the spec's `modify_spec/1`. It adds every reached schema, `<Name>Inbound`, `<Name>Outbound` and `ChannelError`. Regenerate the client after changing a declaration or a schema.
- Put a contract that isn't a channel's, such as a document format the client also decodes, into the spec with `OaskitChannels.Spec.put_schemas!(spec, root, namespace, prefix)`. Its components are named as a channel's are.
- Call `OaskitChannels.warmup!(MyAppWeb.Endpoint)` when the application starts. It builds what casts inbound payloads, which is all prod needs.
- A schema edited after its channel compiled isn't re-verified by the compiler. `Spec.merge!/2` and `warmup!/1` re-check every schema rule and raise `OaskitChannels.SchemaError`, so the spec task and the boot catch it.

## Tests

`use OaskitChannels.Test` imports `Phoenix.ChannelTest` with a `push/3` that remembers each push, plus `assert_reply_spec/4`, `assert_push_spec/4` and `assert_broadcast_spec/4`. Each asserts like its Phoenix counterpart, checks the JSON the client would receive against the declaration, raises `OaskitChannels.Test.SpecError` on a mismatch, and returns the payload.

`OaskitChannels.Test.warm_outbound!/1` builds the root of the `validate_outbound` checks ahead of the first message, for a test that times a node's first messages, which prod never checks.
