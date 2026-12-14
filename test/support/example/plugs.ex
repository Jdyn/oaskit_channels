defmodule Example.CountingPlug do
  @moduledoc false
  @behaviour OaskitChannels.Plug

  alias OaskitChannels.Context

  @impl OaskitChannels.Plug
  def call(socket, payload, context, _opts) do
    send(socket.transport_pid, {:plug, __MODULE__, context.event, payload})

    {:cont, socket, payload,
     Context.assign(context, :count, Map.get(context.assigns, :count, 0) + 1)}
  end
end

defmodule Example.HaltingPlug do
  @moduledoc false
  @behaviour OaskitChannels.Plug

  alias OaskitChannels.ChannelError

  @impl OaskitChannels.Plug
  def call(socket, payload, context, _opts) do
    send(socket.transport_pid, {:plug, __MODULE__, context.event, payload})
    halt(socket.assigns[:halt], socket, payload, context)
  end

  defp halt(nil, socket, payload, context), do: {:cont, socket, payload, context}

  defp halt(:reply, socket, _payload, _context),
    do: {:reply, {:error, ChannelError.unknown_event()}, socket}

  defp halt(:noreply, socket, _payload, _context), do: {:noreply, socket}

  defp halt(:invalid_reply, socket, _payload, _context),
    do: {:reply, {:error, %{"code" => 429}}, socket}

  defp halt(:stop, socket, _payload, _context), do: {:stop, :normal, socket}

  defp halt(:stop_reply, socket, _payload, _context),
    do: {:stop, :normal, {:error, ChannelError.unknown_event()}, socket}
end
