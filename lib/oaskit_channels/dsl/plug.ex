defmodule OaskitChannels.Dsl.Plug do
  @moduledoc "A `plug` declaration."

  defstruct [:module, opts: [], __spark_metadata__: nil]

  @type t :: %__MODULE__{
          module: module(),
          opts: OaskitChannels.Plug.opts(),
          __spark_metadata__: Spark.Dsl.Entity.spark_meta() | nil
        }
end
