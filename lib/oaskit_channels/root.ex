defmodule OaskitChannels.Root do
  @moduledoc false

  alias JSV.Ref
  alias OaskitChannels.ChannelError
  alias OaskitChannels.Components
  alias OaskitChannels.Contract
  alias OaskitChannels.Info

  @type key :: JSV.Key.pointer()
  @type outbound_id ::
          {:reply, String.t(), :ok | :error} | {:subscription, String.t()} | :channel_error
  @type outbound :: {JSV.Root.t(), %{outbound_id() => key()}}

  @spec inbound(module()) :: JSV.Root.t()
  def inbound(channel) do
    cached({__MODULE__, :inbound, channel}, [channel], fn -> build_inbound(channel) end)
  end

  @spec outbound(module()) :: outbound()
  def outbound(channel) do
    case Info.channel_spec(channel) do
      {:ok, spec_module} ->
        cached({__MODULE__, :outbound, channel}, [channel, spec_module], fn ->
          spec_outbound(channel, spec_module)
        end)

      :error ->
        cached({__MODULE__, :outbound, channel}, [channel], fn -> contract_outbound(channel) end)
    end
  end

  @spec build_opts() :: [JSV.build_opt()]
  def build_opts, do: [default_meta: JSV.default_meta(), formats: true, atoms: true]

  @spec payload_key(String.t()) :: key()
  def payload_key(event), do: {:pointer, :root, payload_path(event)}

  defp build_inbound(channel) do
    %Contract{inbound: inbound} = Contract.of(channel)

    definitions =
      Map.new(inbound, &{payload_name(&1.event), &1.payload || Contract.empty_object()})

    paths = Map.new(inbound, &{&1.event, payload_path(&1.event)})
    {root, _keys} = build(%{"$defs" => definitions}, build_opts(), paths)
    root
  end

  defp spec_outbound(channel, spec_module) do
    paths =
      channel
      |> Contract.of()
      |> outbound_schemas()
      |> Map.new(fn {id, _schema} -> {id, component_path(channel, id)} end)

    spec_module
    |> spec_document()
    |> merged!(channel, spec_module)
    |> build(spec_module.jsv_opts(), paths)
  end

  defp merged!(spec, channel, spec_module) do
    inbound = Components.inbound_name(channel)

    if get_in(spec, ["components", "schemas", inbound]) do
      spec
    else
      raise ArgumentError,
            "#{inspect(channel)} names #{inspect(spec_module)} as its spec, which has no #{inbound} component: merge the endpoint that routes the channel into it with OaskitChannels.Spec.merge!/2"
    end
  end

  defp contract_outbound(channel) do
    schemas = channel |> Contract.of() |> outbound_schemas()
    definitions = Map.new(schemas, fn {id, schema} -> {definition_name(id), schema} end)
    paths = Map.new(schemas, fn {id, _schema} -> {id, ["$defs", definition_name(id)]} end)
    build(%{"$defs" => definitions}, build_opts(), paths)
  end

  defp build(document, opts, paths) do
    {:root, _normal, ctx} = JSV.build_add!(JSV.build_init!(opts), document)

    {keys, ctx} =
      Enum.map_reduce(paths, ctx, fn {id, path}, ctx ->
        {key, ctx} = JSV.build_key!(ctx, Ref.pointer!(path, :root))
        {{id, key}, ctx}
      end)

    {JSV.to_root!(ctx, :root), Map.new(keys)}
  end

  defp cached(term_key, modules, build) do
    version = Enum.map(modules, & &1.__info__(:md5))

    case :persistent_term.get(term_key, nil) do
      {^version, built} ->
        built

      _missing_or_stale ->
        built = build.()
        :persistent_term.put(term_key, {version, built})
        built
    end
  end

  defp spec_document(spec_module) do
    library = Phoenix.json_library()
    spec_module |> Oaskit.to_json!() |> library.decode!()
  end

  defp outbound_schemas(%Contract{inbound: inbound, outbound: outbound}) do
    replies =
      for %{event: event} = entry <- inbound,
          {status, schema} <- [ok: entry.ok, error: entry.error],
          not is_nil(schema),
          do: {{:reply, event, status}, schema}

    subscriptions = for {event, schema} <- outbound, do: {{:subscription, event}, schema}

    [{:channel_error, ChannelError} | replies ++ subscriptions]
  end

  defp component_path(_channel, :channel_error),
    do: ["components", "schemas", Components.channel_error_name()]

  defp component_path(channel, {:reply, event, status}) do
    properties = ["properties", event, "properties", Atom.to_string(status)]
    ["components", "schemas", Components.inbound_name(channel) | properties]
  end

  defp component_path(channel, {:subscription, event}),
    do: ["components", "schemas", Components.outbound_name(channel), "properties", event]

  defp definition_name(:channel_error), do: "channel_error"
  defp definition_name({:reply, event, status}), do: "reply:#{event}:#{status}"
  defp definition_name({:subscription, event}), do: "subscription:" <> event

  defp payload_name(event), do: "payload:" <> event
  defp payload_path(event), do: ["$defs", payload_name(event)]
end
