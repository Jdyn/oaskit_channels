defmodule OaskitChannels.Verifiers.Join do
  @moduledoc false
  use Spark.Dsl.Verifier

  alias OaskitChannels.Dsl.Join
  alias OaskitChannels.Info
  alias OaskitChannels.Verifiers.Entities
  alias Spark.Error.DslError

  @impl Spark.Dsl.Verifier
  def verify(dsl) do
    dsl
    |> Info.events()
    |> Enum.filter(&is_struct(&1, Join))
    |> case do
      [] ->
        {:error, missing(dsl)}

      [join] ->
        join |> ok_errors(dsl) |> Entities.result()

      [_first | extra] ->
        {:error, Enum.map(extra, &Entities.error(dsl, &1, "a channel has exactly one join"))}
    end
  end

  defp ok_errors(%Join{replies: replies} = join, dsl) do
    if Enum.any?(replies, &(&1 == :ok or match?({:ok, _schema}, &1))) do
      []
    else
      [
        Entities.error(
          dsl,
          join,
          "join must declare an ok reply: Phoenix replies to every successful join"
        )
      ]
    end
  end

  defp missing(dsl) do
    DslError.exception(
      module: Info.module(dsl),
      message: "a channel has exactly one join, and none is declared",
      path: [:join]
    )
  end
end
