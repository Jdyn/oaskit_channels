defmodule OaskitChannels.Spec do
  @moduledoc """
  Puts channel schemas into an OpenAPI spec.

  In an ash_oaskit spec module:

      @impl AshOaskit.Spec
      def modify_spec(spec), do: OaskitChannels.Spec.merge!(spec, MyAppWeb.Endpoint)

  For each channel behind the endpoint's `OaskitChannels.Socket`s, `components.schemas` gets
  every schema module the channel reaches, named `<schema_prefix><path below
  schema_namespace>`, or, for a module under a namespace the channel shares (`shared_schemas`),
  `<prefix><path below that namespace>`, the one name every channel sharing it gives it, plus
  `<name>Inbound` and `<name>Outbound`, the event maps the client's `typedChannel` is typed
  with, and `ChannelError`. Schema modules stay modules: OpenAPI
  normalization expands them and turns references between them into `$ref`s. `put_schemas!/4`
  adds a contract that isn't a channel's the same way.
  """

  alias OaskitChannels.Components
  alias OaskitChannels.Contract
  alias OaskitChannels.SchemaChecks
  alias OaskitChannels.Socket

  @doc """
  Adds the components of the endpoint's channels to `spec`, which it returns unchanged when
  there are none.

  Raises `OaskitChannels.SchemaError` when a channel's schemas break the rules its declarations
  are verified against, and `ArgumentError` when a component name is already taken or one module
  would get two names.
  """
  @spec merge!(map(), module()) :: map()
  def merge!(spec, endpoint) do
    case Socket.channels(endpoint) do
      [] -> spec
      channels -> put_components!(spec, channels |> Enum.flat_map(&components!/1) |> named!())
    end
  end

  @doc """
  Adds schema module `root` and every schema module it reaches to `spec`'s components, named as a
  channel's are: `prefix` plus the module's path below `namespace`. For a contract that isn't a
  channel's, such as a document format the client also decodes.

  Raises `ArgumentError` when a reached module isn't under `namespace` or a component name is
  already taken.
  """
  @spec put_schemas!(map(), module(), module(), String.t()) :: map()
  def put_schemas!(spec, root, namespace, prefix) do
    components =
      [root]
      |> Components.modules()
      |> Enum.map(&{Components.name!(namespace, prefix, &1), &1})
      |> named!()

    put_components!(spec, components)
  end

  defp components!(channel) do
    SchemaChecks.check!(channel)
    contract = Contract.of(channel)

    modules =
      contract
      |> Contract.schemas()
      |> Components.modules()
      |> Enum.map(&{name!(channel, &1), &1})

    modules ++
      [
        {Components.inbound_name(channel), inbound(contract)},
        {Components.outbound_name(channel), outbound(contract)}
      ]
  end

  defp named!(components) do
    components = Enum.uniq(components)

    components |> Enum.group_by(&elem(&1, 1), &elem(&1, 0)) |> Enum.each(&single_name!/1)
    components |> Enum.group_by(&elem(&1, 0), &elem(&1, 1)) |> Enum.each(&single_schema!/1)

    Map.new(components)
  end

  defp single_name!({module, [first, second | _rest]}) when is_atom(module),
    do: raise(ArgumentError, "#{inspect(module)} would be named both #{first} and #{second}")

  defp single_name!(_named_once), do: :ok

  defp single_schema!({name, [_first, _second | _rest]}),
    do: raise(ArgumentError, "#{name} would name more than one schema")

  defp single_schema!(_one_schema), do: :ok

  defp put_components!(spec, components) do
    existing = get_in(spec, ["components", "schemas"]) || %{}

    case existing |> Map.keys() |> Enum.filter(&Map.has_key?(components, &1)) do
      [] ->
        put_in(spec, [Access.key("components", %{}), "schemas"], Map.merge(existing, components))

      taken ->
        raise ArgumentError,
              "component names already in the spec: #{Enum.join(Enum.sort(taken), ", ")}"
    end
  end

  defp name!(channel, module) do
    case Components.name(channel, module) do
      {:ok, name} ->
        name

      :error ->
        raise ArgumentError,
              "#{inspect(module)} isn't under #{inspect(channel)}'s schema_namespace nor a namespace it shares"
    end
  end

  defp inbound(%Contract{inbound: entries}),
    do: closed_object(Enum.map(entries, &{&1.event, entry(&1)}))

  defp outbound(%Contract{outbound: subscriptions}), do: closed_object(subscriptions)

  defp entry(entry) do
    fields =
      Enum.reject(
        [payload: entry.payload, ok: entry.ok, error: entry.error],
        &is_nil(elem(&1, 1))
      )

    closed_object(fields)
  end

  defp closed_object(fields) do
    %{
      type: :object,
      properties: Map.new(fields),
      required: Enum.map(fields, &elem(&1, 0)),
      additionalProperties: false
    }
  end
end
