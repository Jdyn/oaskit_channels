defmodule OaskitChannels.TestTest do
  use ExUnit.Case, async: true
  use OaskitChannels.Test

  alias Example.Protocol
  alias OaskitChannels.ChannelError
  alias OaskitChannels.Test.SpecError

  @endpoint Example.Endpoint

  defp joined(channel, topic, params, assigns) do
    {:ok, _reply, socket} =
      Example.Socket
      |> socket("user", assigns)
      |> subscribe_and_join(channel, "#{topic}:#{System.unique_integer()}", params)

    socket
  end

  defp room, do: joined(Example.RoomChannel, "room", %{"name" => "ada"}, %{})
  defp faulty(assigns \\ %{}), do: joined(Example.FaultyChannel, "faulty", %{}, assigns)

  describe "assert_reply_spec" do
    test "passes on a declared reply, binds the pattern and returns the reply" do
      ref = push(room(), "ping", %{"t" => 1.5})

      assert %Protocol.Pong{server_t: server_t} =
               assert_reply_spec(ref, :ok, %Protocol.Pong{t: t})

      assert t == 1.5
      assert is_integer(server_t)
    end

    test "passes on a ChannelError for an unknown event" do
      ref = push(room(), "chat", %{})

      assert %ChannelError{reason: :unknown_event} = assert_reply_spec(ref, :error)
    end

    test "raises on a reply that doesn't match" do
      ref = push(faulty(), "async_reply", %{})

      error = assert_raise SpecError, fn -> assert_reply_spec(ref, :ok) end

      assert error.message =~
               ~s(Example.FaultyChannel's :ok reply to "async_reply" doesn't match its schema)

      assert error.message =~ "value is not of type number"
      assert error.message =~ ~s(payload: %{t: "soon"})
    end

    test "raises on a ref it didn't push" do
      ref = Phoenix.ChannelTest.push(room(), "ping", %{"t" => 1})

      assert_raise ArgumentError, ~r/wasn't returned by OaskitChannels.Test.push\/3/, fn ->
        assert_reply_spec(ref, :ok)
      end
    end
  end

  describe "assert_push_spec" do
    test "passes on a declared push and returns the payload" do
      socket = faulty(%{outgoing: {:push, %Protocol.Tick{beat: [1, 2, "racing"]}}})
      push(socket, "send_outgoing", %{})

      assert assert_push_spec(socket, "tick", %Protocol.Tick{beat: [_seq, _at, "racing"]}) ==
               %Protocol.Tick{beat: [1, 2, "racing"]}
    end

    test "raises on a push that doesn't match" do
      socket = faulty(%{outgoing: {:raw_push, "tick", %Protocol.Tick{beat: [1, 2]}}})
      push(socket, "send_outgoing", %{})

      error = assert_raise SpecError, fn -> assert_push_spec(socket, "tick") end

      assert error.message =~ ~s(Example.FaultyChannel's "tick" push doesn't match its schema)
      assert error.message =~ "payload: %Example.Protocol.Tick{beat: [1, 2]}"
    end
  end

  describe "assert_broadcast_spec" do
    test "passes on a declared broadcast and returns the payload" do
      socket = room()
      push(socket, "new_msg", %{"body" => "hi"})

      assert %Protocol.Message{body: "hi"} = assert_broadcast_spec(socket, "message")
    end

    test "raises on a raw broadcast that doesn't match" do
      socket = room()
      Example.Endpoint.broadcast(socket.topic, "tick", %Protocol.Tick{beat: [1, 2, "lobby"]})

      error = assert_raise SpecError, fn -> assert_broadcast_spec(socket, "tick") end

      assert error.message =~ ~s(Example.RoomChannel's "tick" push doesn't match its schema)
    end

    test "raises on an undeclared broadcast" do
      socket = room()
      Example.Endpoint.broadcast(socket.topic, "chat", %{})

      assert_raise SpecError, ~r/"chat" push isn't declared/, fn ->
        assert_broadcast_spec(socket, "chat")
      end
    end
  end
end
