defmodule OaskitChannels.Contract do
  @moduledoc false

  alias OaskitChannels.ChannelError
  alias OaskitChannels.Info

  @join_event "phx_join"
  @empty_object %{type: :object, maxProperties: 0}

  defstruct inbound: [], outbound: []

  @type schema :: module() | map()
  @type entry :: %{
          event: String.t(),
          payload: schema() | nil,
          ok: schema() | nil,
          error: schema()
        }
  @type t :: %__MODULE__{inbound: [entry()], outbound: [{String.t(), schema()}]}

  @spec join_event() :: String.t()
  def join_event, do: @join_event

  @spec empty_object() :: map()
  def empty_object, do: @empty_object

  @spec of(Info.channel()) :: t()
  def of(channel) do
    joins =
      channel
      |> Info.join()
      |> List.wrap()
      |> Enum.map(&entry(@join_event, &1.payload, &1.replies))

    operations =
      channel
      |> Info.operations()
      |> Enum.map(&entry(Atom.to_string(&1.event), &1.payload, &1.replies))

    subscriptions =
      channel
      |> Info.subscriptions()
      |> Enum.map(&{Atom.to_string(&1.event), &1.payload})

    %__MODULE__{inbound: joins ++ operations, outbound: subscriptions}
  end

  @spec entry(String.t(), module() | nil, OaskitChannels.Dsl.replies()) :: entry()
  def entry(event, payload, replies) do
    %{event: event, payload: payload, ok: ok_schema(replies), error: error_schema(replies)}
  end

  @spec schemas(t()) :: [schema()]
  def schemas(%__MODULE__{inbound: inbound, outbound: outbound}) do
    inbound
    |> Enum.flat_map(&[&1.payload, &1.ok, &1.error])
    |> Enum.concat(Enum.map(outbound, &elem(&1, 1)))
    |> Enum.reject(&is_nil/1)
  end

  defp ok_schema(replies), do: reply_schema(replies, :ok)

  defp error_schema(replies) do
    case reply_schema(replies, :error) do
      nil -> ChannelError
      schema -> %{anyOf: [ChannelError, schema]}
    end
  end

  defp reply_schema(replies, status) do
    Enum.find_value(replies, fn
      ^status -> @empty_object
      {^status, schema} -> schema
      _other -> nil
    end)
  end
end
