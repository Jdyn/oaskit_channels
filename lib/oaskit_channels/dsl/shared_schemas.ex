defmodule OaskitChannels.Dsl.SharedSchemas do
  @moduledoc """
  A `shared_schemas` declaration: a namespace outside the channel's own whose schemas it may
  reach, named `prefix` plus each module's path below `namespace` by every channel that shares it.
  """

  defstruct [:namespace, prefix: "", __spark_metadata__: nil]

  @type t :: %__MODULE__{
          namespace: module(),
          prefix: String.t(),
          __spark_metadata__: Spark.Dsl.Entity.spark_meta() | nil
        }
end
