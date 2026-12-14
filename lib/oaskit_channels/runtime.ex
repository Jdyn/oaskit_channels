defmodule OaskitChannels.Runtime do
  @moduledoc false

  alias OaskitChannels.ChannelError
  alias OaskitChannels.Context
  alias OaskitChannels.Outbound
  alias OaskitChannels.Root

  @check_outbound Outbound.enabled?()

  @type route :: %{event: String.t(), payload_key: Root.key(), payload?: boolean()}
  @type handler :: (term(), term(), Phoenix.Socket.t() -> term())
  @type plugs :: [{module(), OaskitChannels.Plug.opts()}]

  @spec join(module(), route(), handler(), String.t(), map(), Phoenix.Socket.t()) :: term()
  def join(channel, route, handler, topic, params, socket) do
    case cast(channel, route, params) do
      {:ok, argument} ->
        topic |> handler.(argument, socket) |> checked_join(channel, route.event)

      {:error, error} ->
        {:error, error}
    end
  end

  @spec handle_in(module(), plugs(), route(), handler(), map(), Phoenix.Socket.t()) :: term()
  def handle_in(channel, plugs, route, handler, payload, socket) do
    case run_plugs(plugs, socket, payload, %Context{event: route.event}) do
      {:cont, socket, payload, context} ->
        dispatch(channel, route, handler, {payload, context}, socket)

      halted ->
        checked(halted, channel, route.event)
    end
  end

  @spec handle_unknown(module(), plugs(), String.t(), map(), Phoenix.Socket.t()) :: term()
  def handle_unknown(channel, plugs, event, payload, socket) do
    case run_plugs(plugs, socket, payload, %Context{event: event}) do
      {:cont, socket, _payload, _context} ->
        {:reply, {:error, ChannelError.unknown_event()}, socket}

      halted ->
        checked(halted, channel, event)
    end
  end

  @spec handle_out(String.t(), term(), Phoenix.Socket.t()) :: {:noreply, Phoenix.Socket.t()}
  def handle_out(event, payload, socket) do
    Phoenix.Channel.push(socket, event, payload)
    {:noreply, socket}
  end

  defp dispatch(channel, route, handler, {payload, context}, socket) do
    case cast(channel, route, payload) do
      {:ok, argument} ->
        argument |> handler.(context, socket) |> checked(channel, route.event)

      {:error, error} ->
        {:reply, {:error, error}, socket}
    end
  end

  defp cast(channel, %{payload_key: key, payload?: payload?}, payload) do
    case JSV.validate(payload, Root.inbound(channel), key: key, cast: true) do
      {:ok, cast} when payload? -> {:ok, cast}
      {:ok, _empty} -> {:ok, nil}
      {:error, error} -> {:error, ChannelError.invalid_payload(error)}
    end
  end

  defp run_plugs([], socket, payload, context), do: {:cont, socket, payload, context}

  defp run_plugs([{plug, opts} | plugs], socket, payload, context) do
    case plug.call(socket, payload, context, opts) do
      {:cont, socket, payload, context} -> run_plugs(plugs, socket, payload, context)
      halted -> halted
    end
  end

  defp checked_join(result, channel, event) do
    if @check_outbound, do: check_join!(result, channel, event)
    result
  end

  defp checked(result, channel, event) do
    if @check_outbound, do: check_result!(result, channel, event)
    result
  end

  defp check_join!({:ok, _socket}, channel, event), do: Outbound.check_reply!(channel, event, :ok)

  defp check_join!({:ok, reply, _socket}, channel, event),
    do: Outbound.check_reply!(channel, event, {:ok, reply})

  defp check_join!({:error, reply}, channel, event),
    do: Outbound.check_reply!(channel, event, {:error, reply})

  defp check_result!({:reply, reply, _socket}, channel, event),
    do: Outbound.check_reply!(channel, event, reply)

  defp check_result!({:stop, _reason, reply, _socket}, channel, event),
    do: Outbound.check_reply!(channel, event, reply)

  defp check_result!(_result, _channel, _event), do: :ok
end
