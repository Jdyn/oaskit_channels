defmodule OaskitChannels.Transformers.DefineCallbacks do
  @moduledoc false
  use Spark.Dsl.Transformer

  alias OaskitChannels.Contract
  alias OaskitChannels.Info
  alias OaskitChannels.Root
  alias Spark.Dsl.Transformer
  alias Spark.Error.DslError

  @generated [join: 3, handle_in: 3, handle_out: 3]

  @impl Transformer
  def transform(dsl) do
    module = Transformer.get_persisted(dsl, :module)

    case refusal(module) do
      nil -> {:ok, define(dsl)}
      message -> {:error, DslError.exception(module: module, path: [:channel], message: message)}
    end
  end

  defp refusal(module) do
    defined = Enum.filter(@generated, &Module.defines?(module, &1))

    cond do
      defined != [] ->
        "#{Enum.map_join(defined, ", ", fn {name, arity} -> "#{name}/#{arity}" end)} is generated from the DSL: declare a join, operation or subscription instead of defining it"

      Module.get_attribute(module, :phoenix_intercepts) != [] ->
        "a channel never intercepts: broadcasts stay on the fastlane, and a push to one channel is a declared subscription sent with push/2"

      true ->
        nil
    end
  end

  defp define(dsl) do
    plugs = dsl |> Info.plugs() |> Enum.map(&{&1.module, &1.opts}) |> Macro.escape()
    operations = Enum.map(Info.operations(dsl), &{route(&1), handler(dsl, &1)})
    subscriptions = Enum.map(Info.subscriptions(dsl), &{&1.payload, event(&1)})

    Transformer.eval(
      dsl,
      [],
      quote do
        unquote(join(dsl))
        unquote(subscription_events(subscriptions))
        unquote(handle_out(Enum.map(subscriptions, &elem(&1, 1))))

        @impl Phoenix.Channel
        def handle_in(event, payload, socket)

        unquote_splicing(
          for {route, handler} <- operations do
            quote do
              def handle_in(unquote(route.event), payload, socket) do
                OaskitChannels.Runtime.handle_in(
                  __MODULE__,
                  unquote(plugs),
                  unquote(Macro.escape(route)),
                  unquote(handler),
                  payload,
                  socket
                )
              end
            end
          end
        )

        def handle_in(event, payload, socket) do
          OaskitChannels.Runtime.handle_unknown(
            __MODULE__,
            unquote(plugs),
            event,
            payload,
            socket
          )
        end
      end
    )
  end

  defp join(dsl) do
    case Info.join(dsl) do
      nil ->
        nil

      join ->
        quote do
          @impl Phoenix.Channel
          def join(topic, payload, socket) do
            OaskitChannels.Runtime.join(
              __MODULE__,
              unquote(Macro.escape(route(join))),
              unquote(handler(dsl, join)),
              topic,
              payload,
              socket
            )
          end
        end
    end
  end

  defp subscription_events(subscriptions) do
    quote do
      @doc false
      def __subscription_event__(payload)

      unquote_splicing(
        for {payload, event} <- subscriptions do
          quote do
            def __subscription_event__(unquote(payload)), do: {:ok, unquote(event)}
          end
        end
      )

      def __subscription_event__(_payload), do: :error
    end
  end

  defp handle_out([]), do: nil

  defp handle_out(events) do
    quote do
      @impl Phoenix.Channel
      def handle_out(event, payload, socket) when event in unquote(events),
        do: OaskitChannels.Runtime.handle_out(event, payload, socket)
    end
  end

  defp route(entity) do
    event = event(entity)
    %{event: event, payload_key: Root.payload_key(event), payload?: not is_nil(entity.payload)}
  end

  defp handler(dsl, entity) do
    {module, function} = Info.handler(dsl, entity)

    quote do
      &(unquote(module).unquote(function) / 3)
    end
  end

  defp event(%{event: event}), do: Atom.to_string(event)
  defp event(_join), do: Contract.join_event()
end
