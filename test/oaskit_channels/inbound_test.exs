defmodule OaskitChannels.InboundTest do
  use ExUnit.Case, async: true

  import Phoenix.ChannelTest

  alias Example.CountingPlug
  alias Example.HaltingPlug
  alias Example.Protocol
  alias Example.RoomChannel
  alias OaskitChannels.ChannelError
  alias OaskitChannels.Context

  @endpoint Example.Endpoint

  defp join_room(assigns \\ %{}) do
    {:ok, %Protocol.Room{name: "ada"}, socket} =
      Example.Socket
      |> socket("user", assigns)
      |> subscribe_and_join(RoomChannel, "room:#{System.unique_integer()}", %{"name" => "ada"})

    socket
  end

  describe "join" do
    test "casts valid params and replies with the handler's reply" do
      socket = join_room()

      assert socket.assigns.name == "ada"
      refute_received {:plug, _plug, _event, _payload}
    end

    test "rejects invalid params with a ChannelError" do
      assert {:error, %ChannelError{reason: :invalid_payload, errors: [%{path: "/name"}]}} =
               Example.Socket
               |> socket("user", %{})
               |> subscribe_and_join(RoomChannel, "room:invalid", %{"name" => ""})
    end

    test "returns the handler's error" do
      assert {:error, %Protocol.Refused{reason: "full"}} =
               Example.Socket
               |> socket("user", %{})
               |> subscribe_and_join(RoomChannel, "room:full", %{"name" => "ada"})
    end
  end

  describe "operations" do
    test "a valid payload reaches the handler as a struct" do
      ref = push(join_room(), "new_msg", %{"body" => "hello"})

      assert_reply ref, :ok, %Protocol.Message{
        body: "hello",
        author: %Protocol.Author{name: "ada"}
      }

      assert_broadcast "message", %Protocol.Message{body: "hello"}
    end

    test "an invalid payload gets a ChannelError and never reaches the handler" do
      ref = push(join_room(), "new_msg", %{"body" => ""})

      assert_reply ref, :error, %ChannelError{
        reason: :invalid_payload,
        errors: [%{path: "/body", message: "value length must be at least 1 but is 0"}]
      }

      refute_broadcast "message", _message, 0
    end

    test "an operation without a payload accepts only an empty object and gets nil" do
      socket = join_room()

      push(socket, "typing", %{})
      assert_receive {:typing, %Context{event: "typing"}}

      ref = push(socket, "typing", %{"at" => 1})
      assert_reply ref, :error, %ChannelError{reason: :invalid_payload}
      refute_received {:typing, _context}
    end

    test "a handler in another module" do
      socket = join_room()
      monitor = Process.monitor(socket.channel_pid)

      push(socket, "leave", %{})

      assert_receive {:DOWN, ^monitor, :process, _pid, :normal}
    end
  end

  describe "unknown events" do
    test "run the plugs, then reply unknown_event" do
      ref = push(join_room(), "chat", %{"body" => "hi"})

      assert_receive {:plug, CountingPlug, "chat", %{"body" => "hi"}}
      assert_receive {:plug, HaltingPlug, "chat", %{"body" => "hi"}}
      assert_reply ref, :error, %ChannelError{reason: :unknown_event, errors: nil}
    end
  end

  describe "plugs" do
    test "run in declaration order on the raw payload, and their context reaches the handler" do
      push(join_room(), "typing", %{})

      assert_receive {:plug, first, "typing", %{}}
      assert_receive {:plug, second, "typing", %{}}
      assert [first, second] == [CountingPlug, HaltingPlug]
      assert_receive {:typing, %Context{event: "typing", assigns: %{count: 1}}}
    end

    test "a reply halts before validation and the handler" do
      ref = push(join_room(%{halt: :reply}), "typing", %{"invalid" => true})

      assert_reply ref, :error, %ChannelError{reason: :unknown_event}
      refute_received {:typing, _context}
    end

    test "a noreply halts before validation and the handler" do
      socket = join_room(%{halt: :noreply})
      ref = push(socket, "typing", %{"invalid" => true})

      assert_receive {:plug, HaltingPlug, "typing", _payload}
      :sys.get_state(socket.channel_pid)
      refute_reply ref, _status, _payload, 0
      refute_received {:typing, _context}
    end

    test "a stop halts and stops the channel" do
      socket = join_room(%{halt: :stop})
      monitor = Process.monitor(socket.channel_pid)

      push(socket, "typing", %{})

      assert_receive {:DOWN, ^monitor, :process, _pid, :normal}
      refute_received {:typing, _context}
    end

    test "a stop with a reply replies, then stops the channel" do
      socket = join_room(%{halt: :stop_reply})
      monitor = Process.monitor(socket.channel_pid)

      ref = push(socket, "typing", %{})

      assert_reply ref, :error, %ChannelError{reason: :unknown_event}
      assert_receive {:DOWN, ^monitor, :process, _pid, :normal}
      refute_received {:typing, _context}
    end
  end

  describe "Context" do
    test "assign/3 adds to the assigns" do
      context =
        %Context{event: "ping"} |> Context.assign(:count, 1) |> Context.assign(:seen, true)

      assert context == %Context{event: "ping", assigns: %{count: 1, seen: true}}
    end
  end

  describe "ChannelError" do
    test "invalid_payload/1 lists each invalid value by JSON pointer" do
      root = JSV.build!(Protocol.Message)
      {:error, error} = JSV.validate(%{"body" => 1, "author" => %{"name" => 2}}, root)

      assert %ChannelError{reason: :invalid_payload, errors: errors} =
               ChannelError.invalid_payload(error)

      assert Enum.sort(errors) == [
               %{path: "/author/name", message: "value is not of type string"},
               %{path: "/body", message: "value is not of type string"}
             ]
    end

    test "a missing property points at its parent" do
      {:error, error} = JSV.validate(%{}, JSV.build!(Protocol.Ping))

      assert %ChannelError{errors: [%{path: "", message: message}]} =
               ChannelError.invalid_payload(error)

      assert message =~ "t"
    end

    test "encodes without errors when there are none" do
      assert JSON.encode!(ChannelError.unknown_event()) == ~s({"reason":"unknown_event"})
      assert Jason.encode!(ChannelError.unknown_event()) == ~s({"reason":"unknown_event"})
    end

    test "encodes to a value its own schema accepts" do
      {:error, error} = JSV.validate(%{}, JSV.build!(Protocol.Ping))
      reply = ChannelError.invalid_payload(error)
      root = JSV.build!(ChannelError)

      for encode <- [&JSON.encode!/1, &Jason.encode!/1] do
        assert {:ok, _decoded} =
                 reply |> encode.() |> JSON.decode!() |> JSV.validate(root, cast: false)
      end
    end
  end
end
