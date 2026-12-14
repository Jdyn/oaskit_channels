defmodule OaskitChannels.Verifiers.Handlers do
  @moduledoc false
  use Spark.Dsl.Verifier

  alias OaskitChannels.Dsl.Join
  alias OaskitChannels.Dsl.Operation
  alias OaskitChannels.Info
  alias OaskitChannels.Verifiers.Entities

  @callbacks [:join, :handle_in, :handle_out, :handle_call, :code_change]

  @impl Spark.Dsl.Verifier
  def verify(dsl) do
    dsl
    |> Info.events()
    |> Enum.filter(&(is_struct(&1, Join) or is_struct(&1, Operation)))
    |> Enum.flat_map(&errors(dsl, &1))
    |> Entities.result()
  end

  defp errors(dsl, entity) do
    channel = Info.module(dsl)
    {module, function} = Info.handler(dsl, entity)

    cond do
      module == channel and not valid_name?(function) ->
        [
          Entities.error(
            dsl,
            entity,
            "#{inspect(function)} isn't a valid function name; set handler: {Module, :function}"
          )
        ]

      module == channel and function in @callbacks ->
        [
          Entities.error(
            dsl,
            entity,
            "#{function}/3 is a Phoenix.Channel callback; set handler: {Module, :function}"
          )
        ]

      Code.ensure_loaded?(module) and function_exported?(module, function, 3) ->
        []

      true ->
        [
          Entities.error(
            dsl,
            entity,
            "the handler #{inspect(module)}.#{function}/3 isn't a public function"
          )
        ]
    end
  end

  defp valid_name?(function), do: Macro.classify_atom(function) == :identifier
end
