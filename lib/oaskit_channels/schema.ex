defmodule OaskitChannels.Schema do
  @moduledoc """
  Schema helpers for channel payloads.

  Objects are JSV `defschema` modules, so inbound payloads are cast to structs, and a pushed
  payload's struct names its subscription. A tuple can't be a `defschema`, because `defschema`
  needs an object, so a tuple is a plain module whose `json_schema/0` returns `tuple/1`, sent as
  a field of a `defschema`:

      defmodule MyApp.Protocol.Tick.Beat do
        def json_schema, do: OaskitChannels.Schema.tuple([%{type: :integer}, MyApp.Protocol.Phase])
      end
  """

  @doc """
  The strict tuple form: `prefixItems` with `items: false` and `minItems` set to the length.

  Only this form makes JSV and the generated TypeScript tuple agree on the length.
  """
  @spec tuple([JSV.native_schema()]) :: map()
  def tuple(items) when is_list(items) and items != [] do
    %{type: :array, prefixItems: items, items: false, minItems: length(items)}
  end
end
