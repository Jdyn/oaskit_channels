defmodule OaskitChannels.Components do
  @moduledoc false

  alias OaskitChannels.ChannelError
  alias OaskitChannels.Info

  @channel_error "ChannelError"

  @type schema :: JSV.native_schema()

  @spec modules([schema()]) :: [module()]
  def modules(schemas) do
    schemas
    |> Enum.reduce([], &collect_modules/2)
    |> Enum.reverse()
  end

  @spec nodes([schema()]) :: [map()]
  def nodes(schemas) do
    module_schemas = schemas |> modules() |> Enum.map(& &1.json_schema())
    Enum.flat_map(schemas ++ module_schemas, &maps/1)
  end

  @spec channel_error_name() :: String.t()
  def channel_error_name, do: @channel_error

  @spec inbound_name(Info.channel()) :: String.t()
  def inbound_name(channel), do: Info.name(channel) <> "Inbound"

  @spec outbound_name(Info.channel()) :: String.t()
  def outbound_name(channel), do: Info.name(channel) <> "Outbound"

  @spec name(Info.channel(), module()) :: {:ok, String.t()} | :error
  def name(_channel, ChannelError), do: {:ok, @channel_error}

  def name(channel, module) do
    channel
    |> namespaces()
    |> Enum.find_value(:error, fn {namespace, prefix} ->
      case name(namespace, prefix, module) do
        {:ok, name} -> {:ok, name}
        :error -> nil
      end
    end)
  end

  defp namespaces(channel) do
    own = {Info.channel_schema_namespace!(channel), Info.channel_schema_prefix!(channel)}
    [own | Enum.map(Info.shared_schemas(channel), &{&1.namespace, &1.prefix})]
  end

  @spec name(module(), String.t(), module()) :: {:ok, String.t()} | :error
  def name(namespace, prefix, module) do
    namespace = Module.split(namespace)

    case module |> Module.split() |> Enum.split(length(namespace)) do
      {^namespace, [_ | _] = rest} -> {:ok, Enum.join([prefix | rest])}
      _outside -> :error
    end
  end

  @spec name!(module(), String.t(), module()) :: String.t()
  def name!(namespace, prefix, module) do
    case name(namespace, prefix, module) do
      {:ok, name} -> name
      :error -> raise ArgumentError, "#{inspect(module)} isn't under #{inspect(namespace)}"
    end
  end

  @spec fetch(map(), atom()) :: {:ok, term()} | :error
  def fetch(schema, keyword) do
    case Map.fetch(schema, keyword) do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(schema, Atom.to_string(keyword))
    end
  end

  defp collect_modules(schema, seen) when is_atom(schema) do
    if schema not in seen and JSV.Schema.schema_module?(schema) do
      collect_modules(schema.json_schema(), [schema | seen])
    else
      seen
    end
  end

  defp collect_modules(schema, seen) when is_map(schema),
    do: schema |> Map.values() |> Enum.reduce(seen, &collect_modules/2)

  defp collect_modules(schema, seen) when is_list(schema),
    do: Enum.reduce(schema, seen, &collect_modules/2)

  defp collect_modules(_value, seen), do: seen

  defp maps(schema) when is_map(schema),
    do: [schema | schema |> Map.values() |> Enum.flat_map(&maps/1)]

  defp maps(schema) when is_list(schema), do: Enum.flat_map(schema, &maps/1)
  defp maps(_value), do: []
end
