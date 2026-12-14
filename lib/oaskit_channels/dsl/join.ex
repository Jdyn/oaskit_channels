defmodule OaskitChannels.Dsl.Join do
  @moduledoc "The `join` declaration."

  defstruct [:handler, :payload, replies: [:ok], __spark_metadata__: nil]

  @type t :: %__MODULE__{
          handler: atom() | {module(), atom()},
          payload: module() | nil,
          replies: OaskitChannels.Dsl.replies(),
          __spark_metadata__: Spark.Dsl.Entity.spark_meta() | nil
        }
end
