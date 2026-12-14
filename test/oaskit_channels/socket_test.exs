defmodule OaskitChannels.SocketTest do
  use ExUnit.Case, async: true

  alias Example.Protocol
  alias OaskitChannels.OutboundError
  alias OaskitChannels.Root
  alias OaskitChannels.Socket
  alias Phoenix.Socket.Broadcast

  test "routing stays Phoenix's own" do
    assert Example.Socket.__channel__("room:1") == {Example.RoomChannel, []}
    assert Example.Socket.__channel__("lobby") == nil
  end

  test "lists the endpoint's channels once each" do
    assert Socket.channels(Example.Endpoint) == [Example.RoomChannel]

    assert Socket.channels(Example.SharedEndpoint) == [
             Example.RoomChannel,
             Example.LobbyChannel
           ]

    assert Socket.channels(Example.EmptyEndpoint) == []
  end

  test "finds the channel a topic is routed to" do
    assert Socket.channel_for(Example.SharedEndpoint, "lobby") == Example.LobbyChannel
    assert Socket.channel_for(Example.SharedEndpoint, "room:1") == Example.RoomChannel
    assert Socket.channel_for(Example.SharedEndpoint, "chat:1") == nil
  end

  test "raises on a channel that doesn't use OaskitChannels.Channel" do
    message =
      "Example.PlainChannel is routed by Example.MisroutedSocket, an OaskitChannels.Socket, but doesn't use OaskitChannels.Channel"

    assert_raise ArgumentError, message, fn -> Socket.channels(Example.MisroutedEndpoint) end

    assert_raise ArgumentError, message, fn ->
      OaskitChannels.warmup!(Example.MisroutedEndpoint)
    end
  end

  test "warmup!/1 builds the inbound root of every channel" do
    :persistent_term.erase({Root, :inbound, Example.LobbyChannel})

    assert OaskitChannels.warmup!(Example.SharedEndpoint) == :ok

    md5 = Example.LobbyChannel.__info__(:md5)
    assert {[^md5], %JSV.Root{}} = :persistent_term.get({Root, :inbound, Example.LobbyChannel})
  end

  test "OaskitChannels.Test.warm_outbound!/1 builds the outbound root of every channel" do
    :persistent_term.erase({Root, :outbound, Example.LobbyChannel})

    assert OaskitChannels.Test.warm_outbound!(Example.SharedEndpoint) == :ok

    md5 = Example.LobbyChannel.__info__(:md5)

    assert {[^md5 | _spec], {%JSV.Root{}, _keys}} =
             :persistent_term.get({Root, :outbound, Example.LobbyChannel})
  end

  test "warmup!/1 never builds a channel's spec" do
    namespace = inspect(Module.concat(__MODULE__, "Unbuilt"))

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{namespace}.Spec do
        def spec, do: raise("the spec was built")
      end

      defmodule #{namespace}.Story do
        use JSV.Schema
        defschema headline: string(), writer: %{"$ref": "#/components/schemas/Writer"}
      end

      defmodule #{namespace}.Channel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}
          schema_prefix "Unbuilt"
          spec #{namespace}.Spec
        end

        join :join_unbuilt
        subscription :story, payload: #{namespace}.Story

        def join_unbuilt(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.Socket do
        use OaskitChannels.Socket
        channel "unbuilt", #{namespace}.Channel
      end

      defmodule #{namespace}.Endpoint do
        use Phoenix.Endpoint, otp_app: :oaskit_channels
        socket "/socket", #{namespace}.Socket, websocket: true, longpoll: false
      end
      """)
    end)

    assert OaskitChannels.warmup!(Module.concat(__MODULE__, "Unbuilt.Endpoint")) == :ok
  end

  describe "broadcast/3 and broadcast!/3" do
    setup do
      Example.Endpoint.subscribe("room:broadcast")
    end

    test "broadcast a valid payload under the event of its payload's subscription" do
      assert OaskitChannels.broadcast(Example.Endpoint, "room:broadcast", tick([1, 2, "racing"])) ==
               :ok

      assert OaskitChannels.broadcast!(Example.Endpoint, "room:broadcast", tick([3, 4, "racing"])) ==
               :ok

      assert_receive %Broadcast{event: "tick", payload: %Protocol.Tick{beat: [1, 2, "racing"]}}
      assert_receive %Broadcast{event: "tick", payload: %Protocol.Tick{beat: [3, 4, "racing"]}}
    end

    test "raise on an invalid payload without broadcasting" do
      assert_raise OutboundError,
                   ~r/Example.RoomChannel's "tick" push doesn't match its schema/,
                   fn ->
                     OaskitChannels.broadcast(Example.Endpoint, "room:broadcast", tick([1, 2]))
                   end

      assert_raise OutboundError,
                   "Example.RoomChannel has no subscription whose payload is Example.Protocol.Ping",
                   fn ->
                     OaskitChannels.broadcast!(
                       Example.Endpoint,
                       "room:broadcast",
                       %Protocol.Ping{t: 1}
                     )
                   end

      refute_received %Broadcast{}
    end

    test "raise on a topic no channel is routed to" do
      assert_raise OutboundError,
                   ~s(no OaskitChannels.Socket on Example.Endpoint routes "chat:1"),
                   fn ->
                     OaskitChannels.broadcast(Example.Endpoint, "chat:1", tick([1, 2, "racing"]))
                   end
    end
  end

  describe "local_broadcast/3 and local_broadcast!/3" do
    @story %Protocol.Story{headline: "Launch", writer: %{name: "ada"}}

    setup do
      Example.NewsEndpoint.subscribe("news:wire")
    end

    test "deliver a payload checked against the channel's spec" do
      assert OaskitChannels.local_broadcast(Example.NewsEndpoint, "news:wire", @story) == :ok
      assert OaskitChannels.local_broadcast!(Example.NewsEndpoint, "news:wire", @story) == :ok

      assert_receive %Broadcast{topic: "news:wire", event: "story", payload: @story}
      assert_receive %Broadcast{topic: "news:wire", event: "story", payload: @story}
    end

    test "raise on an invalid payload without broadcasting" do
      invalid = put_in(@story.writer.name, 1)

      assert_raise OutboundError,
                   ~r/Example.NewsChannel's "story" push doesn't match its schema/,
                   fn ->
                     OaskitChannels.local_broadcast(Example.NewsEndpoint, "news:wire", invalid)
                   end

      assert_raise OutboundError,
                   ~r/has no subscription whose payload is Example.Protocol.Ping/,
                   fn ->
                     OaskitChannels.local_broadcast!(
                       Example.NewsEndpoint,
                       "news:wire",
                       %Protocol.Ping{
                         t: 1
                       }
                     )
                   end

      refute_received %Broadcast{}
    end

    test "raise on a topic no channel is routed to" do
      assert_raise OutboundError,
                   ~s(no OaskitChannels.Socket on Example.NewsEndpoint routes "sports"),
                   fn ->
                     OaskitChannels.local_broadcast(Example.NewsEndpoint, "sports", @story)
                   end
    end
  end

  defp tick(beat), do: %Protocol.Tick{beat: beat}
end
