defmodule OaskitChannels.Info do
  @moduledoc """
  Introspection for channels declared with `OaskitChannels.Channel`.

  Every function takes the channel module or, inside Spark transformers and verifiers, its DSL
  state.
  """
  use Spark.InfoGenerator, extension: OaskitChannels.Dsl, sections: [:channel, :events]

  alias OaskitChannels.Dsl.Join
  alias OaskitChannels.Dsl.Operation
  alias OaskitChannels.Dsl.Plug
  alias OaskitChannels.Dsl.SharedSchemas
  alias OaskitChannels.Dsl.Subscription

  @type channel :: module() | map()
  @type entity :: Join.t() | Operation.t() | Subscription.t()

  @doc "The channel module."
  @spec module(channel()) :: module()
  def module(channel), do: Spark.Dsl.Extension.get_persisted(channel, :module)

  @doc "The base name of the channel's event-map components."
  @spec name(channel()) :: String.t()
  def name(channel) do
    case channel_name(channel) do
      {:ok, name} -> name
      :error -> channel |> module() |> Module.split() |> List.last()
    end
  end

  @doc "The `shared_schemas` declarations, in order."
  @spec shared_schemas(channel()) :: [SharedSchemas.t()]
  def shared_schemas(channel), do: channel(channel)

  @doc "The `join` declaration, or `nil` when there is none."
  @spec join(channel()) :: Join.t() | nil
  def join(channel), do: channel |> events() |> Enum.find(&is_struct(&1, Join))

  @doc "The `plug` declarations, in order."
  @spec plugs(channel()) :: [Plug.t()]
  def plugs(channel), do: of_type(channel, Plug)

  @doc "The `operation` declarations, in order."
  @spec operations(channel()) :: [Operation.t()]
  def operations(channel), do: of_type(channel, Operation)

  @doc "The `subscription` declarations, in order."
  @spec subscriptions(channel()) :: [Subscription.t()]
  def subscriptions(channel), do: of_type(channel, Subscription)

  @doc "The `{module, function}` a `join` or `operation` declaration calls."
  @spec handler(channel(), Join.t() | Operation.t()) :: {module(), atom()}
  def handler(_channel, %{handler: {module, function}}), do: {module, function}
  def handler(channel, %Join{handler: function}), do: {module(channel), function}
  def handler(channel, %Operation{event: event, handler: nil}), do: {module(channel), event}

  defp of_type(channel, type), do: channel |> events() |> Enum.filter(&is_struct(&1, type))
end
