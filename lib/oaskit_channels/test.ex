defmodule OaskitChannels.Test do
  @moduledoc """
  Channel test helpers that check messages against their declarations.

      use OaskitChannels.Test

  imports `Phoenix.ChannelTest`, with this module's `push/3` in place of Phoenix's, and the
  assertions below. Each one asserts like its Phoenix counterpart, then checks the JSON form of
  the message, which is what the client receives, against the channel's declaration, and
  raises `OaskitChannels.Test.SpecError` on a mismatch. They complement the `validate_outbound`
  checks: they also catch messages sent around them, such as a raw `Endpoint.broadcast/3` or an
  async `Phoenix.Channel.reply/2`.
  """

  alias OaskitChannels.Outbound
  alias OaskitChannels.Root
  alias OaskitChannels.Socket
  alias OaskitChannels.Test.SpecError

  @doc false
  defmacro __using__(_opts) do
    quote do
      import OaskitChannels.Test,
        only: [
          push: 2,
          push: 3,
          assert_reply_spec: 2,
          assert_reply_spec: 3,
          assert_reply_spec: 4,
          assert_push_spec: 2,
          assert_push_spec: 3,
          assert_push_spec: 4,
          assert_broadcast_spec: 2,
          assert_broadcast_spec: 3,
          assert_broadcast_spec: 4
        ]

      import Phoenix.ChannelTest, except: [push: 2, push: 3]
    end
  end

  @doc """
  `Phoenix.ChannelTest.push/3`, remembering the channel and event of the returned ref for
  `assert_reply_spec/4`.
  """
  @spec push(Phoenix.Socket.t(), String.t(), map()) :: reference()
  def push(%Phoenix.Socket{} = socket, event, payload \\ %{}) do
    ref = Phoenix.ChannelTest.push(socket, event, payload)
    Process.put({__MODULE__, ref}, {socket.channel, event})
    ref
  end

  @doc """
  Asserts a reply to the push behind `ref` with `status` and a payload matching `pattern`, then
  checks it against the event's declared replies, `ChannelError` included for `:error`.
  Returns the payload.
  """
  defmacro assert_reply_spec(ref, status, pattern \\ quote(do: _), timeout \\ receive_timeout()) do
    quote do
      require ExUnit.Assertions

      ref = unquote(ref)
      status = unquote(status)

      ExUnit.Assertions.assert_receive(
        %Phoenix.Socket.Reply{ref: ^ref, status: ^status, payload: unquote(pattern) = payload},
        unquote(timeout)
      )

      OaskitChannels.Test.__check_reply__(ref, status, payload)
    end
  end

  @doc """
  Asserts a push of `event` with a payload matching `pattern`, then checks it against
  `socket.channel`'s subscription. Returns the payload.
  """
  defmacro assert_push_spec(socket, event, pattern \\ quote(do: _), timeout \\ receive_timeout()) do
    message(Phoenix.Socket.Message, socket, event, pattern, timeout)
  end

  @doc """
  Asserts a broadcast of `event` with a payload matching `pattern`, then checks it against
  `socket.channel`'s subscription. Returns the payload.
  """
  defmacro assert_broadcast_spec(
             socket,
             event,
             pattern \\ quote(do: _),
             timeout \\ receive_timeout()
           ) do
    message(Phoenix.Socket.Broadcast, socket, event, pattern, timeout)
  end

  @doc """
  Builds the root the `validate_outbound` checks of every channel behind `endpoint` use, which
  they otherwise build on the node's first check. For a test that times a node's first messages,
  which prod, with the checks off, never pays for.
  """
  @spec warm_outbound!(module()) :: :ok
  def warm_outbound!(endpoint), do: endpoint |> Socket.channels() |> Enum.each(&Root.outbound/1)

  @doc false
  @spec __check_reply__(reference(), atom(), term()) :: term()
  def __check_reply__(ref, status, payload) do
    case Process.get({__MODULE__, ref}) do
      {channel, event} -> channel |> Outbound.check_reply(event, {status, payload}) |> ok!()
      nil -> raise ArgumentError, "#{inspect(ref)} wasn't returned by OaskitChannels.Test.push/3"
    end

    payload
  end

  @doc false
  @spec __check_push__(Phoenix.Socket.t(), String.t(), term()) :: term()
  def __check_push__(%Phoenix.Socket{channel: channel}, event, payload) do
    channel |> Outbound.check_push(event, payload) |> ok!()
    payload
  end

  defp message(struct, socket, event, pattern, timeout) do
    quote do
      require ExUnit.Assertions

      event = unquote(event)

      ExUnit.Assertions.assert_receive(
        %unquote(struct){event: ^event, payload: unquote(pattern) = payload},
        unquote(timeout)
      )

      OaskitChannels.Test.__check_push__(unquote(socket), event, payload)
    end
  end

  defp receive_timeout, do: Application.fetch_env!(:ex_unit, :assert_receive_timeout)

  defp ok!(:ok), do: :ok
  defp ok!({:error, message}), do: raise(SpecError, message)
end
