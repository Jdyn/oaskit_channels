defmodule OaskitChannels.ChannelError do
  @moduledoc """
  The error reply for a payload that fails validation or an event the channel doesn't declare.

  Its component is always named `ChannelError`. `errors` lists each invalid value as its JSON
  pointer and JSV's message, and is absent for `:unknown_event`.
  """
  use JSV.Schema

  @type reason :: :invalid_payload | :unknown_event
  @type error :: %{path: String.t(), message: String.t()}
  @type t :: %__MODULE__{reason: reason(), errors: [error()] | nil}

  defschema %{
    type: :object,
    title: "ChannelError",
    properties: %{
      reason: %{enum: ["invalid_payload", "unknown_event"]},
      errors:
        array_of(%{
          type: :object,
          properties: %{path: string(), message: string()},
          required: [:path, :message]
        })
    },
    required: [:reason],
    additionalProperties: false
  }

  @doc "The reply for a payload that fails validation."
  @spec invalid_payload(JSV.ValidationError.t()) :: t()
  def invalid_payload(%JSV.ValidationError{} = error) do
    %{details: units} =
      JSV.normalize_error(error, min_error_level: JSV.ErrorFormatter.level_cause())

    %__MODULE__{reason: :invalid_payload, errors: Enum.flat_map(units, &unit_errors/1)}
  end

  @doc "The reply for an event the channel doesn't declare."
  @spec unknown_event() :: t()
  def unknown_event, do: %__MODULE__{reason: :unknown_event}

  @doc false
  @spec to_json(t()) :: map()
  def to_json(%__MODULE__{reason: reason, errors: nil}), do: %{reason: reason}
  def to_json(%__MODULE__{reason: reason, errors: errors}), do: %{reason: reason, errors: errors}

  defp unit_errors(%{instanceLocation: "#" <> pointer, errors: errors}) do
    Enum.map(errors, &%{path: pointer, message: &1.message})
  end

  defimpl JSON.Encoder do
    def encode(error, encoder), do: encoder.(OaskitChannels.ChannelError.to_json(error), encoder)
  end

  if Code.ensure_loaded?(Jason.Encoder) do
    defimpl Jason.Encoder do
      def encode(error, opts),
        do: Jason.Encode.map(OaskitChannels.ChannelError.to_json(error), opts)
    end
  end
end
