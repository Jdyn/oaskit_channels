defmodule OaskitChannels.Dsl.Subscription do
  @moduledoc "A `subscription` declaration: a server-to-client event."

  defstruct [:event, :payload, __spark_metadata__: nil]

  @type t :: %__MODULE__{
          event: atom(),
          payload: module(),
          __spark_metadata__: Spark.Dsl.Entity.spark_meta() | nil
        }
end
