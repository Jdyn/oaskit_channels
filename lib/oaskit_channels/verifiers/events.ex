defmodule OaskitChannels.Verifiers.Events do
  @moduledoc false
  use Spark.Dsl.Verifier

  alias OaskitChannels.Info
  alias OaskitChannels.Verifiers.Entities

  @impl Spark.Dsl.Verifier
  def verify(dsl) do
    subscriptions = Info.subscriptions(dsl)

    Entities.result(
      event_errors(dsl, Info.operations(dsl)) ++
        event_errors(dsl, subscriptions) ++ payload_errors(dsl, subscriptions)
    )
  end

  defp event_errors(dsl, entities) do
    reserved =
      for entity <- entities,
          reserved?(entity.event),
          do: Entities.error(dsl, entity, reserved_message(entity.event))

    duplicates =
      for entity <- duplicates(entities, & &1.event),
          do: Entities.error(dsl, entity, "#{inspect(entity.event)} is declared more than once")

    reserved ++ duplicates
  end

  defp payload_errors(dsl, subscriptions) do
    for subscription <- duplicates(subscriptions, & &1.payload),
        first = Enum.find(subscriptions, &(&1.payload == subscription.payload)),
        do: Entities.error(dsl, subscription, shared_payload_message(subscription, first))
  end

  defp reserved?(event), do: event |> Atom.to_string() |> String.starts_with?("phx_")

  defp reserved_message(event), do: "#{inspect(event)} starts with phx_, which Phoenix reserves"

  defp shared_payload_message(subscription, first),
    do:
      "#{inspect(subscription.payload)} is already the payload of #{inspect(first.event)}: a payload's module names its event, so no two subscriptions share one"

  defp duplicates(entities, key) do
    {_seen, duplicates} =
      Enum.reduce(entities, {MapSet.new(), []}, fn entity, {seen, duplicates} ->
        if MapSet.member?(seen, key.(entity)) do
          {seen, [entity | duplicates]}
        else
          {MapSet.put(seen, key.(entity)), duplicates}
        end
      end)

    Enum.reverse(duplicates)
  end
end
