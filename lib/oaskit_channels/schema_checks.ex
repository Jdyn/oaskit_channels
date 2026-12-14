defmodule OaskitChannels.SchemaChecks do
  @moduledoc false

  alias OaskitChannels.Components
  alias OaskitChannels.Dsl
  alias OaskitChannels.Dsl.Plug
  alias OaskitChannels.Dsl.Subscription
  alias OaskitChannels.Info
  alias OaskitChannels.Root
  alias OaskitChannels.SchemaError

  @missing_section "a channel needs a `channel do ... end` section with a schema_namespace"

  @type problem :: {Dsl.entity() | :channel, String.t()}

  @spec check!(Info.channel()) :: :ok
  def check!(channel) do
    case problems(channel) do
      [] -> :ok
      problems -> raise SchemaError, channel: Info.module(channel), problems: problems
    end
  end

  @spec problems(Info.channel()) :: [problem()]
  def problems(channel) do
    case Info.channel_schema_namespace(channel) do
      {:ok, namespace} -> rule_problems(channel, namespace)
      :error -> [{:channel, @missing_section}]
    end
  end

  defp rule_problems(channel, namespace) do
    declared = declared(channel)

    Enum.flat_map(rules(channel, namespace, declared), fn {find, message} ->
      first_findings(declared, find, message)
    end) ++
      component_ref_problems(channel, declared) ++
      struct_problems(channel) ++ empty_payload_problems(channel)
  end

  defp empty_payload_problems(channel) do
    for {entity, [payload]} <- payloads(channel),
        empty_object?(payload),
        do:
          {entity,
           "#{inspect(payload)} is an empty object: an event without a payload leaves payload out, so it accepts only {} and its handler gets nil"}
  end

  defp empty_object?(payload) do
    schema = if JSV.Schema.schema_module?(payload), do: payload.json_schema(), else: payload

    is_map(schema) and Components.fetch(schema, :type) in [{:ok, :object}, {:ok, "object"}] and
      Components.fetch(schema, :properties) in [:error, {:ok, %{}}] and
      Components.fetch(schema, :additionalProperties) in [:error, {:ok, false}] and
      Components.fetch(schema, :patternProperties) == :error
  end

  defp struct_problems(channel) do
    for %Subscription{payload: payload} = subscription <- Info.subscriptions(channel),
        JSV.Schema.schema_module?(payload),
        not function_exported?(payload, :__struct__, 0),
        do:
          {subscription,
           "#{inspect(payload)} isn't a struct: a subscription's payload is a defschema module, whose struct names its event; send a tuple as a field of one"}
  end

  defp component_ref_problems(channel, declared) do
    case Info.channel_spec(channel) do
      {:ok, spec} ->
        first_findings(
          payloads(channel),
          &component_refs/1,
          &"an inbound payload reaches #{inspect(&1)}, but payloads are cast without #{inspect(spec)}; reference the spec's components only from replies and subscriptions"
        )

      :error ->
        first_findings(
          declared,
          &component_refs/1,
          &"#{inspect(&1)} references the host spec's components; name that spec with the channel's spec option"
        )
    end
  end

  defp rules(channel, namespace, declared) do
    shared = shared_names(channel, declared)

    [
      {&Enum.reject(&1, fn schema -> JSV.Schema.schema_module?(schema) end),
       &"#{inspect(&1)} isn't a schema module: it must define json_schema/0"},
      {&(&1
         |> Components.modules()
         |> Enum.filter(fn module -> Components.name(channel, module) == :error end)),
       &"#{inspect(&1)} isn't under the channel's schema_namespace #{inspect(namespace)}#{shared_namespaces(channel)}"},
      {&(&1 |> Components.nodes() |> Enum.flat_map(fn node -> loose_tuple(node) end)),
       fn {node, length} ->
         "prefixItems must use the strict form built by OaskitChannels.Schema.tuple/1 (items: false, minItems: #{length}): #{inspect(node)}"
       end},
      {&(&1
         |> Components.nodes()
         |> Enum.filter(fn node -> Components.fetch(node, :const) != :error end)),
       &"a schema uses const, which the client generates as a runtime value: omit an ack's payload, or send a flag as a boolean: #{inspect(&1)}"},
      {&(&1 |> Components.nodes() |> Enum.flat_map(fn node -> jsv_title(node) end)),
       &"a schema is titled #{inspect(&1)}, a name JSV gives modules called Key, Ref, Root, Schema, Validator or Builder; rename the module or set its title"},
      {&(&1
         |> Components.modules()
         |> Enum.flat_map(fn module -> shared_name(channel, shared, module) end)),
       &"#{inspect(Map.fetch!(shared, &1))} all get the component name #{&1}; rename one of them"},
      {&(&1
         |> Enum.reject(fn schema -> reaches_component?(schema) end)
         |> Enum.flat_map(fn schema -> build_error(schema) end)),
       fn {schema, error} -> "#{inspect(schema)} doesn't build: #{Exception.message(error)}" end}
    ]
  end

  defp shared_namespaces(channel) do
    case Info.shared_schemas(channel) do
      [] ->
        ""

      shared ->
        " nor a namespace it shares, " <> Enum.map_join(shared, ", ", &inspect(&1.namespace))
    end
  end

  defp declared(channel) do
    channel
    |> Info.events()
    |> Enum.flat_map(fn
      %Plug{} -> []
      %Subscription{payload: payload} = subscription -> [{subscription, [payload]}]
      %{payload: payload, replies: replies} = entity -> [{entity, declared(payload, replies)}]
    end)
  end

  defp payloads(channel) do
    for %{payload: payload} = entity <- [Info.join(channel) | Info.operations(channel)],
        not is_nil(payload),
        do: {entity, [payload]}
  end

  defp declared(payload, replies) do
    reply_schemas = for {_status, schema} <- replies, do: schema
    Enum.reject([payload | reply_schemas], &is_nil/1)
  end

  defp first_findings(declared, find, message) do
    {problems, _seen} =
      Enum.flat_map_reduce(declared, MapSet.new(), fn {entity, schemas}, seen ->
        findings = schemas |> find.() |> Enum.uniq() |> Enum.reject(&MapSet.member?(seen, &1))
        {Enum.map(findings, &{entity, message.(&1)}), Enum.into(findings, seen)}
      end)

    problems
  end

  defp loose_tuple(node) do
    with {:ok, items} <- Components.fetch(node, :prefixItems),
         false <- strict?(node, length(items)) do
      [{node, length(items)}]
    else
      _strict_or_not_a_tuple -> []
    end
  end

  defp strict?(node, length) do
    Components.fetch(node, :items) == {:ok, false} and
      Components.fetch(node, :minItems) == {:ok, length}
  end

  defp reaches_component?(schema), do: component_refs([schema]) != []

  defp component_refs(schemas),
    do: schemas |> Components.nodes() |> Enum.flat_map(fn node -> component_ref(node) end)

  defp component_ref(node) do
    case Components.fetch(node, :"$ref") do
      {:ok, "#/components/" <> _rest = ref} -> [ref]
      _other -> []
    end
  end

  defp jsv_title(node) do
    case Components.fetch(node, :title) do
      {:ok, "JSV." <> _rest = title} -> [title]
      _other -> []
    end
  end

  defp shared_names(channel, declared) do
    declared
    |> Enum.flat_map(&elem(&1, 1))
    |> Components.modules()
    |> Enum.flat_map(&named(channel, &1))
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.filter(&match?({_name, [_first, _second | _rest]}, &1))
  end

  defp shared_name(channel, shared, module) do
    for {name, _module} <- named(channel, module), Map.has_key?(shared, name), do: name
  end

  defp named(channel, module) do
    case Components.name(channel, module) do
      {:ok, name} -> [{name, module}]
      :error -> []
    end
  end

  defp build_error(schema) do
    case JSV.build(schema, Root.build_opts()) do
      {:ok, _root} -> []
      {:error, error} -> [{schema, error}]
    end
  end
end
