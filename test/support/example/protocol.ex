defmodule Example.Protocol do
  @moduledoc false
  use JSV.Schema

  defschema JoinRoom, name: string(minLength: 1)
  defschema Room, name: string()
  defschema Refused, reason: string()
  defschema NewMessage, body: string(minLength: 1, maxLength: 280)
  defschema Author, name: string()
  defschema Message, body: string(), author: Example.Protocol.Author
  defschema Ping, t: number()
  defschema Pong, t: number(), server_t: integer()
  defschema Story, headline: string(), writer: %{"$ref": "#/components/schemas/Writer"}
  defschema Tick, beat: Example.Protocol.Tick.Beat
end

defmodule Example.Protocol.Tick.Beat do
  @moduledoc false
  alias Example.Protocol.Tick.Phase

  def json_schema, do: OaskitChannels.Schema.tuple([%{type: :integer}, %{type: :integer}, Phase])
end

defmodule Example.Protocol.Tick.Phase do
  @moduledoc false

  def json_schema, do: %{type: :string, enum: ["countdown", "racing"]}
end
