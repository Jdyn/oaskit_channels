defmodule OaskitChannels.Outbound do
  @moduledoc false

  alias OaskitChannels.OutboundError
  alias OaskitChannels.Root
  alias OaskitChannels.Socket

  @enabled Application.compile_env(:oaskit_channels, :validate_outbound, false)

  @spec enabled?() :: boolean()
  def enabled?, do: @enabled

  @spec route!(module(), String.t(), struct()) :: String.t()
  def route!(endpoint, topic, payload), do: endpoint |> channel!(topic) |> event!(payload)

  @spec event!(module(), struct()) :: String.t()
  def event!(channel, %module{} = payload) do
    module
    |> channel.__subscription_event__()
    |> declared!(channel, module)
    |> checked!(channel, payload)
  end

  defp channel!(endpoint, topic),
    do: endpoint |> Socket.channel_for(topic) |> routed!(endpoint, topic)

  defp routed!(nil, endpoint, topic) do
    raise OutboundError,
          "no OaskitChannels.Socket on #{inspect(endpoint)} routes #{inspect(topic)}"
  end

  defp routed!(channel, _endpoint, _topic), do: channel

  defp declared!({:ok, event}, _channel, _module), do: event

  defp declared!(:error, channel, module) do
    raise OutboundError,
          "#{inspect(channel)} has no subscription whose payload is #{inspect(module)}"
  end

  defp checked!(event, channel, payload) do
    if @enabled, do: check_push!(channel, event, payload)
    event
  end

  @spec check_reply(module(), String.t(), Phoenix.Channel.reply()) :: :ok | {:error, String.t()}
  def check_reply(channel, event, reply) do
    {status, payload} = status_and_payload(reply)
    {root, keys} = Root.outbound(channel)
    subject = "#{inspect(channel)}'s #{inspect(status)} reply to #{inspect(event)}"

    case reply_key(keys, event, status) do
      {:ok, key} -> validate(root, key, payload, subject)
      :error -> {:error, "#{subject} isn't declared: #{inspect(event)} has no #{status} reply"}
    end
  end

  @spec check_push(module(), String.t(), term()) :: :ok | {:error, String.t()}
  def check_push(channel, event, payload) do
    {root, keys} = Root.outbound(channel)
    subject = "#{inspect(channel)}'s #{inspect(event)} push"

    case Map.fetch(keys, {:subscription, event}) do
      {:ok, key} ->
        validate(root, key, payload, subject)

      :error ->
        {:error,
         "#{subject} isn't declared: #{inspect(channel)} has no #{inspect(event)} subscription"}
    end
  end

  @spec check_reply!(module(), String.t(), Phoenix.Channel.reply()) :: :ok
  def check_reply!(channel, event, reply), do: channel |> check_reply(event, reply) |> ok!()

  @spec check_push!(module(), String.t(), term()) :: :ok
  def check_push!(channel, event, payload), do: channel |> check_push(event, payload) |> ok!()

  defp ok!(:ok), do: :ok
  defp ok!({:error, message}), do: raise(OutboundError, message)

  defp status_and_payload({status, payload}) when is_atom(status), do: {status, payload}
  defp status_and_payload(status) when is_atom(status), do: {status, %{}}

  defp reply_key(keys, event, status) do
    case Map.fetch(keys, {:reply, event, status}) do
      {:ok, key} -> {:ok, key}
      :error when status == :error -> Map.fetch(keys, :channel_error)
      :error -> :error
    end
  end

  defp validate(root, key, payload, subject) do
    case json(payload) do
      {:ok, json} ->
        match(root, key, json, payload, subject)

      {:error, exception} ->
        {:error, "#{subject} can't be encoded as JSON: #{Exception.message(exception)}"}
    end
  end

  defp match(root, key, json, payload, subject) do
    case JSV.validate(json, root, key: key, cast: false) do
      {:ok, _json} ->
        :ok

      {:error, error} ->
        {:error,
         "#{subject} doesn't match its schema:\n\n#{Exception.message(error)}\npayload: #{inspect(payload)}"}
    end
  end

  defp json(payload) do
    library = Phoenix.json_library()
    {:ok, payload |> library.encode!() |> library.decode!()}
  rescue
    exception -> {:error, exception}
  end
end
