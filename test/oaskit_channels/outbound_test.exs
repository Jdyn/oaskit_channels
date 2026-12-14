defmodule OaskitChannels.OutboundTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Phoenix.ChannelTest

  alias Example.FaultyChannel
  alias Example.Protocol
  alias OaskitChannels.OutboundError
  alias Phoenix.Socket.Broadcast

  @endpoint Example.Endpoint
  @moduletag :capture_log

  defp join_faulty(assigns) do
    {:ok, _reply, socket} =
      Example.Socket
      |> socket("user", assigns)
      |> subscribe_and_join(FaultyChannel, "faulty:#{System.unique_integer()}")

    socket
  end

  defp crash(event, assigns) do
    Process.flag(:trap_exit, true)
    socket = join_faulty(assigns)
    pid = socket.channel_pid
    ref = push(socket, event, %{})

    assert_receive {:EXIT, ^pid, {%OutboundError{message: message}, _stacktrace}}
    refute_reply ref, _status, _payload, 0
    refute_broadcast "tick", _payload, 0
    message
  end

  defp join_room do
    {:ok, _reply, socket} =
      Example.Socket
      |> socket("user", %{})
      |> subscribe_and_join(Example.RoomChannel, "room:#{System.unique_integer()}", %{
        "name" => "ada"
      })

    socket
  end

  defp tick(beat), do: %Protocol.Tick{beat: beat}

  test "a valid push passes under the event of its payload's subscription" do
    socket = join_faulty(%{outgoing: {:push, tick([1, 2, "racing"])}})
    push(socket, "send_outgoing", %{})

    assert_push "tick", %Protocol.Tick{beat: [1, 2, "racing"]}
  end

  for {name, event, outgoing, message} <- [
        {"an invalid reply", "invalid_reply", nil,
         ~s(Example.FaultyChannel's :ok reply to "invalid_reply" doesn't match its schema)},
        {"an undeclared reply status", "undeclared_reply", nil,
         ~s(Example.FaultyChannel's :ok reply to "undeclared_reply" isn't declared: "undeclared_reply" has no ok reply)},
        {"an invalid reply sent later", "checked_async_reply", nil,
         ~s(Example.FaultyChannel's :ok reply to "checked_async_reply" doesn't match its schema)},
        {"a struct with no JSON encoder", "unencodable_reply", nil,
         ~s(Example.FaultyChannel's :ok reply to "unencodable_reply" can't be encoded as JSON)},
        {"an invalid push", "send_outgoing", {:push, %Protocol.Tick{beat: [1, 2]}},
         ~s(Example.FaultyChannel's "tick" push doesn't match its schema)},
        {"a push of a payload no subscription declares", "send_outgoing",
         {:push, %Protocol.Ping{t: 1}},
         "Example.FaultyChannel has no subscription whose payload is Example.Protocol.Ping"},
        {"an invalid broadcast from the channel", "send_outgoing",
         {:broadcast, %Protocol.Tick{beat: [1, 2, "lobby"]}},
         ~s(Example.FaultyChannel's "tick" push doesn't match its schema)}
      ] do
    test "#{name} raises" do
      assert crash(unquote(event), %{outgoing: unquote(Macro.escape(outgoing))}) =~
               unquote(message)
    end
  end

  test "a schema mismatch names JSV's errors and the payload" do
    message = crash("invalid_reply", %{})

    assert message =~ "value is not of type number"
    assert message =~ ~s(payload: %{t: "soon"})
  end

  test "an invalid plug reply raises" do
    Process.flag(:trap_exit, true)

    {:ok, _reply, socket} =
      Example.Socket
      |> socket("user", %{halt: :invalid_reply})
      |> subscribe_and_join(Example.RoomChannel, "room:#{System.unique_integer()}", %{
        "name" => "ada"
      })

    pid = socket.channel_pid
    push(socket, "typing", %{})

    assert_receive {:EXIT, ^pid, {%OutboundError{message: message}, _stacktrace}}
    assert message =~ ~s(Example.RoomChannel's :error reply to "typing" doesn't match its schema)
  end

  test "an invalid join reply raises" do
    log =
      capture_log(fn ->
        assert {:error, %{reason: "join crashed"}} =
                 Example.Socket
                 |> socket("user", %{})
                 |> subscribe_and_join(FaultyChannel, "faulty:invalid")
      end)

    assert log =~ "(OaskitChannels.OutboundError)"
    assert log =~ ~s(Example.FaultyChannel's :ok reply to "phx_join" doesn't match its schema)
  end

  describe "push/4" do
    test "reaches only the channel process it names, which pushes it to its client" do
      socket = join_room()

      assert OaskitChannels.push(
               Example.Endpoint,
               socket.topic,
               socket.channel_pid,
               tick([1, 2, "racing"])
             ) == :ok

      assert_push "tick", %Protocol.Tick{beat: [1, 2, "racing"]}
      refute_broadcast "tick", _payload, 0
    end

    test "checks the payload in the sender, so nothing reaches the channel" do
      socket = join_room()

      error =
        assert_raise OutboundError, fn ->
          OaskitChannels.push(Example.Endpoint, socket.topic, socket.channel_pid, tick([1, 2]))
        end

      assert error.message =~ ~s(Example.RoomChannel's "tick" push doesn't match its schema)
      assert Process.alive?(socket.channel_pid)
      refute_push "tick", _payload, 0
    end

    test "raises on a payload the topic's channel has no subscription for" do
      socket = join_room()

      assert_raise OutboundError,
                   "Example.RoomChannel has no subscription whose payload is Example.Protocol.Ping",
                   fn ->
                     OaskitChannels.push(
                       Example.Endpoint,
                       socket.topic,
                       socket.channel_pid,
                       %Protocol.Ping{t: 1}
                     )
                   end
    end

    test "raises on a topic no channel is routed to" do
      socket = join_room()

      assert_raise OutboundError,
                   ~s(no OaskitChannels.Socket on Example.Endpoint routes "chat:1"),
                   fn ->
                     OaskitChannels.push(
                       Example.Endpoint,
                       "chat:1",
                       socket.channel_pid,
                       tick([1, 2, "racing"])
                     )
                   end
    end
  end

  test "the generated handle_out/3 takes only declared events" do
    Process.flag(:trap_exit, true)
    socket = join_room()
    pid = socket.channel_pid

    send(pid, %Broadcast{topic: socket.topic, event: "chat", payload: %{}})

    assert_receive {:EXIT, ^pid, {:function_clause, _stacktrace}}
    refute_push "chat", _payload, 0
  end
end
