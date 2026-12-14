defmodule OaskitChannels.Dsl.Operation do
  @moduledoc "An `operation` declaration: a client-to-server event."

  defstruct [:event, :payload, :handler, replies: [], __spark_metadata__: nil]

  @type t :: %__MODULE__{
          event: atom(),
          payload: module() | nil,
          handler: {module(), atom()} | nil,
          replies: OaskitChannels.Dsl.replies(),
          __spark_metadata__: Spark.Dsl.Entity.spark_meta() | nil
        }
end
