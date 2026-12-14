defmodule OaskitChannels.RootTest do
  use ExUnit.Case, async: true

  alias Example.FaultyChannel
  alias Example.NewsChannel
  alias Example.Protocol
  alias Example.RoomChannel
  alias OaskitChannels.ChannelError
  alias OaskitChannels.Root
  alias OaskitChannels.Schema

  defp outbound_key(channel, id) do
    {root, keys} = Root.outbound(channel)
    {root, Map.fetch!(keys, id)}
  end

  defp compile_channel!(name, subscription) do
    namespace = inspect(Module.concat(__MODULE__, name))

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{namespace}.Frame do
        def json_schema, do: #{subscription}
      end

      defmodule #{namespace}.Channel do
        use OaskitChannels.Channel

        channel do
          schema_namespace #{namespace}
          schema_prefix "#{name}"
        end

        join :join_channel
        subscription :frame, payload: #{namespace}.Frame

        def join_channel(_topic, nil, socket), do: {:ok, socket}
      end
      """)
    end)

    Module.concat([__MODULE__, name, Channel])
  end

  describe "inbound/1" do
    test "defines the payload of every join and operation, and nothing outbound" do
      definitions =
        RoomChannel
        |> Root.inbound()
        |> Map.fetch!(:validators)
        |> Map.keys()
        |> Enum.filter(&match?({:pointer, :root, ["$defs", _name]}, &1))

      assert Enum.sort(definitions) ==
               Enum.sort(Enum.map(~w(phx_join new_msg ping typing leave), &Root.payload_key/1))
    end

    test "casts a valid payload to its struct" do
      assert {:ok, %Protocol.Ping{t: 12.5}} =
               JSV.validate(%{"t" => 12.5}, Root.inbound(RoomChannel),
                 key: Root.payload_key("ping"),
                 cast: true
               )
    end

    test "accepts only an empty object for an event without a payload" do
      root = Root.inbound(RoomChannel)

      assert {:ok, %{}} = JSV.validate(%{}, root, key: Root.payload_key("typing"))
      assert {:error, _error} = JSV.validate(%{"a" => 1}, root, key: Root.payload_key("typing"))
    end

    test "builds the channel's root once and serves it from the cache" do
      root = Root.inbound(RoomChannel)
      md5 = RoomChannel.__info__(:md5)

      assert :persistent_term.get({Root, :inbound, RoomChannel}) == {[md5], root}
      assert Root.inbound(RoomChannel) == root
    end

    test "rebuilds a root cached for another version of the module" do
      :persistent_term.put({Root, :inbound, FaultyChannel}, {["stale md5"], :stale})

      assert %JSV.Root{} = Root.inbound(FaultyChannel)
    end
  end

  describe "outbound/1 without a spec" do
    test "keys every reply, every subscription and ChannelError, and no undeclared reply" do
      {_root, keys} = Root.outbound(RoomChannel)

      assert Enum.sort(Map.keys(keys)) ==
               Enum.sort([
                 :channel_error,
                 {:reply, "phx_join", :ok},
                 {:reply, "phx_join", :error},
                 {:reply, "new_msg", :ok},
                 {:reply, "new_msg", :error},
                 {:reply, "ping", :ok},
                 {:reply, "ping", :error},
                 {:reply, "typing", :error},
                 {:reply, "leave", :error},
                 {:subscription, "message"},
                 {:subscription, "tick"}
               ])
    end

    test "error replies accept a ChannelError or the declared error" do
      {root, key} = outbound_key(RoomChannel, {:reply, "phx_join", :error})

      assert {:ok, _reply} = JSV.validate(%{"reason" => "unknown_event"}, root, key: key)
      assert {:ok, _reply} = JSV.validate(%{"reason" => "full"}, root, key: key)
      assert {:error, _error} = JSV.validate(%{"code" => 1}, root, key: key)

      {root, typing} = outbound_key(RoomChannel, {:reply, "typing", :error})
      assert {:ok, _reply} = JSV.validate(%{"reason" => "invalid_payload"}, root, key: typing)
      assert {:error, _error} = JSV.validate(%{"reason" => "full"}, root, key: typing)
    end

    test "a bare reply status is an empty object" do
      {root, key} = outbound_key(FaultyChannel, {:reply, "phx_join", :ok})

      assert {:ok, _reply} = JSV.validate(%{}, root, key: key)
      assert {:error, _error} = JSV.validate(%{"a" => 1}, root, key: key)
    end

    test "tuples are checked in the strict form" do
      {root, key} = outbound_key(RoomChannel, {:subscription, "tick"})

      tick = &%{"beat" => &1}

      assert {:ok, _tick} = JSV.validate(tick.([1, 2, "racing"]), root, key: key)
      assert {:error, _error} = JSV.validate(tick.([1, 2]), root, key: key)
      assert {:error, _error} = JSV.validate(tick.([1, 2, "racing", 4]), root, key: key)
      assert {:error, _error} = JSV.validate(tick.([1, 2, "lobby"]), root, key: key)
    end

    test "the channel error key holds ChannelError" do
      {root, key} = outbound_key(RoomChannel, :channel_error)
      json = ChannelError.to_json(ChannelError.unknown_event())

      assert {:ok, _reply} =
               json |> JSON.encode!() |> JSON.decode!() |> JSV.validate(root, key: key)
    end

    test "an invalid schema body fails the build" do
      channel = compile_channel!("Invalid", "%{type: :array, items: [%{type: :integer}]}")

      assert_raise JSV.BuildError, fn -> Root.outbound(channel) end
    end

    test "is cached under the channel's md5" do
      built = Root.outbound(RoomChannel)
      md5 = RoomChannel.__info__(:md5)

      assert :persistent_term.get({Root, :outbound, RoomChannel}) == {[md5], built}
    end
  end

  describe "outbound/1 with a spec" do
    test "keys the channel's replies, subscriptions and ChannelError in the spec" do
      {_root, keys} = Root.outbound(NewsChannel)

      assert Enum.sort(Map.keys(keys)) ==
               Enum.sort([
                 :channel_error,
                 {:reply, "phx_join", :ok},
                 {:reply, "phx_join", :error},
                 {:reply, "latest", :ok},
                 {:reply, "latest", :error},
                 {:reply, "announce", :error},
                 {:subscription, "story"}
               ])
    end

    test "resolves references to the spec's components" do
      {root, key} = outbound_key(NewsChannel, {:subscription, "story"})
      story = %{"headline" => "Launch", "writer" => %{"name" => "ada"}}

      assert {:ok, _story} = JSV.validate(story, root, key: key)

      assert {:error, _error} =
               JSV.validate(put_in(story, ["writer", "name"], 1), root, key: key)
    end

    test "is cached under the channel's and the spec's md5" do
      built = Root.outbound(NewsChannel)
      md5s = [NewsChannel.__info__(:md5), Example.ApiSpec.__info__(:md5)]

      assert :persistent_term.get({Root, :outbound, NewsChannel}) == {md5s, built}
    end

    test "raises when the spec doesn't merge the channel" do
      namespace = inspect(Module.concat(__MODULE__, "Unmerged"))

      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Code.compile_string("""
        defmodule #{namespace}.Channel do
          use OaskitChannels.Channel

          channel do
            schema_namespace Example.Protocol
            schema_prefix "Unmerged"
            spec Example.ApiSpec
          end

          join :join_channel

          def join_channel(_topic, nil, socket), do: {:ok, socket}
        end
        """)
      end)

      assert_raise ArgumentError, ~r/names Example.ApiSpec as its spec, which has no/, fn ->
        Root.outbound(Module.concat([__MODULE__, "Unmerged", Channel]))
      end
    end
  end

  describe "Schema" do
    test "tuple/1 builds the strict form" do
      assert Schema.tuple([%{type: :integer}, %{type: :string}]) == %{
               type: :array,
               prefixItems: [%{type: :integer}, %{type: :string}],
               items: false,
               minItems: 2
             }
    end

    test "JSV accepts only the exact length" do
      root = JSV.build!(Schema.tuple([%{type: :integer}, %{type: :string}]))

      assert {:ok, [1, "a"]} = JSV.validate([1, "a"], root)
      assert {:error, _error} = JSV.validate([1], root)
      assert {:error, _error} = JSV.validate([1, "a", 2], root)
    end
  end
end
