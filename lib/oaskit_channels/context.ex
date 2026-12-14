defmodule OaskitChannels.Context do
  @moduledoc """
  Per-message data that plugs pass to the handler.

  `event` is the wire event. `assigns` holds whatever the plugs put there with `assign/3`.
  """

  @enforce_keys [:event]
  defstruct [:event, assigns: %{}]

  @type t :: %__MODULE__{event: String.t(), assigns: map()}

  @doc "Puts `value` under `key` in the context's assigns."
  @spec assign(t(), atom(), term()) :: t()
  def assign(%__MODULE__{assigns: assigns} = context, key, value) when is_atom(key) do
    struct!(context, assigns: Map.put(assigns, key, value))
  end
end
