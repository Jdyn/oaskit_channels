defmodule OaskitChannels.SpecTest do
  use ExUnit.Case, async: true

  alias Example.Protocol.Message
  alias OaskitChannels.SchemaError
  alias OaskitChannels.Spec

  @fixture "test/fixtures/room_channel.openapi.json"
  @spec_map %{
    "openapi" => "3.1.0",
    "info" => %{"title" => "Example", "version" => "1.0.0"},
    "paths" => %{},
    "components" => %{"schemas" => %{}}
  }

  defp dump(spec) do
    spec
    |> Oaskit.normalize_spec!()
    |> Oaskit.SpecDumper.to_json!(pretty: true, validation_error_handler: &raise/1)
    |> IO.iodata_to_binary()
  end

  test "the example channel's fragment matches the golden fixture byte for byte" do
    assert dump(Spec.merge!(@spec_map, Example.Endpoint)) <> "\n" == File.read!(@fixture)
  end

  test "the output is deterministic" do
    assert Spec.merge!(@spec_map, Example.Endpoint) == Spec.merge!(@spec_map, Example.Endpoint)

    assert dump(Spec.merge!(@spec_map, Example.Endpoint)) ==
             dump(Spec.merge!(@spec_map, Example.Endpoint))
  end

  test "names every module the channel reaches, including those reached only by $ref" do
    names =
      @spec_map
      |> Spec.merge!(Example.Endpoint)
      |> get_in(["components", "schemas"])
      |> Map.keys()

    assert Enum.sort(names) == [
             "ChannelError",
             "RoomAuthor",
             "RoomChannelInbound",
             "RoomChannelOutbound",
             "RoomJoinRoom",
             "RoomMessage",
             "RoomNewMessage",
             "RoomPing",
             "RoomPong",
             "RoomRefused",
             "RoomRoom",
             "RoomTick",
             "RoomTickBeat",
             "RoomTickPhase"
           ]
  end

  test "a channel with no prefix names another channel's schemas as that channel does" do
    namespace = inspect(Module.concat(__MODULE__, "Shared"))

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{namespace}.Room.Tick do
        use JSV.Schema
        defschema %{type: :object, properties: %{at: %{type: :integer}}, required: [:at]}
      end

      defmodule #{namespace}.Lobby.Joined do
        use JSV.Schema
        defschema %{type: :object, properties: %{tick: #{namespace}.Room.Tick}, required: [:tick]}
      end

      defmodule #{namespace}.RoomChannel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}.Room
          schema_prefix "Room"
        end

        join :join_room
        subscription :tick, payload: #{namespace}.Room.Tick

        def join_room(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.LobbyChannel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}
        end

        join :join_lobby, replies: [ok: #{namespace}.Lobby.Joined]
        subscription :tick, payload: #{namespace}.Room.Tick

        def join_lobby(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.Socket do
        use OaskitChannels.Socket
        channel "room:*", #{namespace}.RoomChannel
        channel "lobby", #{namespace}.LobbyChannel
      end

      defmodule #{namespace}.Endpoint do
        use Phoenix.Endpoint, otp_app: :oaskit_channels
        socket "/socket", #{namespace}.Socket, websocket: true, longpoll: false
      end
      """)
    end)

    names =
      @spec_map
      |> Spec.merge!(Module.concat(__MODULE__, "Shared.Endpoint"))
      |> get_in(["components", "schemas"])
      |> Map.keys()

    assert Enum.sort(names) == [
             "ChannelError",
             "LobbyChannelInbound",
             "LobbyChannelOutbound",
             "LobbyJoined",
             "RoomChannelInbound",
             "RoomChannelOutbound",
             "RoomTick"
           ]
  end

  test "a namespace channels share names each of its schemas once, as every channel sharing it does, declared in the channel's section or a fragment's" do
    namespace = inspect(Module.concat(__MODULE__, "Chat"))

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{namespace}.Payloads.Posted do
        use JSV.Schema
        defschema %{type: :object, properties: %{body: %{type: :string}}, required: [:body]}
      end

      defmodule #{namespace}.Room.Joined do
        use JSV.Schema
        defschema %{type: :object, properties: %{at: %{type: :integer}}, required: [:at]}
      end

      defmodule #{namespace}.RoomChannel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}.Room
          schema_prefix "Room"
          shared_schemas #{namespace}.Payloads, prefix: "Chat"
        end

        join :join_room, replies: [ok: #{namespace}.Room.Joined]
        subscription :posted, payload: #{namespace}.Payloads.Posted

        def join_room(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.Feed do
        use Spark.Dsl.Fragment, of: OaskitChannels.Channel

        channel do
          shared_schemas #{namespace}.Payloads, prefix: "Chat"
        end

        subscription :posted, payload: #{namespace}.Payloads.Posted
      end

      defmodule #{namespace}.LobbyChannel do
        use OaskitChannels.Channel, fragments: [#{namespace}.Feed]

        channel do
          schema_namespace #{namespace}.Lobby
          schema_prefix "Lobby"
        end

        join :join_lobby

        def join_lobby(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.Socket do
        use OaskitChannels.Socket
        channel "room:*", #{namespace}.RoomChannel
        channel "lobby", #{namespace}.LobbyChannel
      end

      defmodule #{namespace}.Endpoint do
        use Phoenix.Endpoint, otp_app: :oaskit_channels
        socket "/socket", #{namespace}.Socket, websocket: true, longpoll: false
      end
      """)
    end)

    schemas =
      @spec_map
      |> Spec.merge!(Module.concat(__MODULE__, "Chat.Endpoint"))
      |> get_in(["components", "schemas"])

    assert Enum.sort(Map.keys(schemas)) == [
             "ChannelError",
             "ChatPosted",
             "LobbyChannelInbound",
             "LobbyChannelOutbound",
             "RoomChannelInbound",
             "RoomChannelOutbound",
             "RoomJoined"
           ]

    for channel <- ["Room", "Lobby"],
        do:
          assert(
            schemas["#{channel}ChannelOutbound"].properties["posted"] ==
              Module.concat(__MODULE__, "Chat.Payloads.Posted")
          )
  end

  test "keeps a channel's references to the host spec's components" do
    story =
      Example.ApiSpec.spec()
      |> Oaskit.normalize_spec!()
      |> get_in(["components", "schemas", "NewsStory", "properties", "writer"])

    assert story == %{"$ref" => "#/components/schemas/Writer"}
    assert Oaskit.to_json!(Example.ApiSpec) =~ ~s("$ref":"#/components/schemas/Writer")
  end

  test "leaves a spec without channels untouched, ChannelError included" do
    assert Spec.merge!(@spec_map, Example.EmptyEndpoint) == @spec_map
  end

  test "adds components to a spec that has none" do
    spec = @spec_map |> Map.delete("components") |> Spec.merge!(Example.Endpoint)

    assert spec == Spec.merge!(@spec_map, Example.Endpoint)
  end

  test "raises on a component name already in the spec" do
    spec = put_in(@spec_map, ["components", "schemas", "RoomRoom"], %{"type" => "object"})

    assert_raise ArgumentError, "component names already in the spec: RoomRoom", fn ->
      Spec.merge!(spec, Example.Endpoint)
    end
  end

  describe "put_schemas!/4" do
    test "names the root and every module it reaches by their path below the namespace" do
      schemas =
        @spec_map
        |> Spec.put_schemas!(Message, Example.Protocol, "Doc")
        |> get_in(["components", "schemas"])

      assert schemas == %{
               "DocMessage" => Message,
               "DocAuthor" => Example.Protocol.Author
             }
    end

    test "raises on a component name already in the spec" do
      spec = put_in(@spec_map, ["components", "schemas", "DocAuthor"], %{"type" => "object"})

      assert_raise ArgumentError, "component names already in the spec: DocAuthor", fn ->
        Spec.put_schemas!(spec, Message, Example.Protocol, "Doc")
      end
    end

    test "raises on a reached module outside the namespace" do
      assert_raise ArgumentError,
                   ~r/Example\.Protocol\.(Author|Message) isn't under Example\.Protocol\.Tick/,
                   fn ->
                     Spec.put_schemas!(
                       @spec_map,
                       Message,
                       Example.Protocol.Tick,
                       "Doc"
                     )
                   end
    end
  end

  test "raises when one module would get two names" do
    assert_raise ArgumentError, ~r/Example.Protocol.(Author|Message) would be named both/, fn ->
      Spec.merge!(@spec_map, Example.SharedEndpoint)
    end
  end

  test "raises on a channel that doesn't use OaskitChannels.Channel" do
    assert_raise ArgumentError,
                 ~r/Example.PlainChannel is routed by Example.MisroutedSocket/,
                 fn ->
                   Spec.merge!(@spec_map, Example.MisroutedEndpoint)
                 end
  end

  test "raises on a schema body that doesn't build" do
    namespace = inspect(Module.concat(__MODULE__, "Invalid"))

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{namespace}.Frame do
        def json_schema, do: %{type: :array, items: [%{type: :integer}]}
      end

      defmodule #{namespace}.Channel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}
          schema_prefix "Invalid"
        end

        join :join_invalid
        subscription :frame, payload: #{namespace}.Frame

        def join_invalid(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.Socket do
        use OaskitChannels.Socket
        channel "invalid", #{namespace}.Channel
      end

      defmodule #{namespace}.Endpoint do
        use Phoenix.Endpoint, otp_app: :oaskit_channels
        socket "/socket", #{namespace}.Socket, websocket: true, longpoll: false
      end
      """)
    end)

    assert_raise SchemaError, ~r/subscription :frame: .*Invalid.Frame doesn't build/, fn ->
      Spec.merge!(@spec_map, Module.concat(__MODULE__, "Invalid.Endpoint"))
    end
  end

  test "checks schemas edited after their channel compiled, which the verifiers never saw" do
    namespace = inspect(Module.concat(__MODULE__, "Edited"))
    endpoint = Module.concat(__MODULE__, "Edited.Endpoint")

    compile = fn tuple ->
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Code.compile_string("""
        defmodule #{namespace}.Frame do
          defstruct [:beat]
          def json_schema, do: %{type: :object, properties: %{beat: #{tuple}}, required: [:beat]}
        end
        """)
      end)
    end

    compile.("OaskitChannels.Schema.tuple([%{type: :integer}, %{type: :string}])")

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{namespace}.Channel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}
          schema_prefix "Edited"
        end

        join :join_edited
        subscription :frame, payload: #{namespace}.Frame

        def join_edited(_topic, nil, socket), do: {:ok, socket}
      end

      defmodule #{namespace}.Socket do
        use OaskitChannels.Socket
        channel "edited", #{namespace}.Channel
      end

      defmodule #{namespace}.Endpoint do
        use Phoenix.Endpoint, otp_app: :oaskit_channels
        socket "/socket", #{namespace}.Socket, websocket: true, longpoll: false
      end
      """)
    end)

    assert %{} = Spec.merge!(@spec_map, endpoint)

    compile.("%{type: :array, prefixItems: [%{type: :integer}, %{type: :string}]}")

    message = ~r/subscription :frame: prefixItems must use the strict form/

    assert_raise SchemaError, message, fn -> Spec.merge!(@spec_map, endpoint) end
    assert_raise SchemaError, message, fn -> OaskitChannels.warmup!(endpoint) end
  end
end
