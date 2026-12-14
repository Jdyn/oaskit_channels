defmodule OaskitChannels.VerifiersTest do
  use ExUnit.Case, async: true

  alias Spark.Error.DslError

  @story """
  defmodule NS.Story do
    use JSV.Schema
    defschema headline: string(), writer: %{"$ref": "#/components/schemas/Writer"}
  end
  """

  @valid_join """
  join :join_channel
  def join_channel(_topic, nil, socket), do: {:ok, socket}
  """

  defp errors(body, opts \\ []) do
    {channel, source} = fixture(body, opts)
    ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source) end)
    dsl = channel.spark_dsl_config()

    for verifier <- OaskitChannels.Dsl.verifiers(),
        {:error, errors} <- [verifier.verify(dsl)],
        %DslError{} = error <- List.wrap(errors),
        do: {error.path, error.message}
  end

  defp refusal(source) do
    ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source) end)
    flunk("the channel compiled")
  rescue
    error in [CompileError, DslError] -> Exception.message(error)
  end

  defp fixture(body, opts) do
    namespace =
      Module.concat(
        __MODULE__,
        Keyword.get(opts, :as, "Fixture#{System.unique_integer([:positive])}")
      )

    expand = &String.replace(&1, "NS", inspect(namespace))

    spec =
      case Keyword.fetch(opts, :spec) do
        {:ok, spec} -> "\n    spec #{inspect(spec)}"
        :error -> ""
      end

    source = """
    #{expand.(Keyword.get(opts, :schemas, ""))}

    defmodule #{inspect(namespace)}.Channel do
      use OaskitChannels.Channel

      channel do
        schema_namespace #{inspect(Keyword.get(opts, :namespace, namespace))}
        schema_prefix "Fixture"#{spec}
      end

      #{expand.(body)}
    end
    """

    {Module.concat(namespace, Channel), source}
  end

  describe "join" do
    test "is required" do
      assert [{[:join], "a channel has exactly one join, and none is declared"}] = errors("")
    end

    test "is declared once" do
      assert [{[:join], "a channel has exactly one join"}] =
               errors(@valid_join <> "join :join_channel")
    end

    test "declares an ok reply" do
      assert [{[:join], message}] =
               errors("""
               join :join_channel, replies: [:error]
               def join_channel(_topic, nil, socket), do: {:ok, socket}
               """)

      assert message =~ "join must declare an ok reply"
    end
  end

  describe "events" do
    test "operations are unique" do
      assert [{[:operation, :ping], ":ping is declared more than once"}] =
               errors(
                 @valid_join <>
                   "operation :ping\noperation :ping\ndef ping(nil, _c, s), do: {:noreply, s}"
               )
    end

    test "subscriptions are unique" do
      assert [{[:subscription, :tick], ":tick is declared more than once"}] =
               errors(
                 @valid_join <>
                   "subscription :tick, payload: Example.Protocol.Ping\nsubscription :tick, payload: Example.Protocol.Pong",
                 namespace: Example.Protocol
               )
    end

    test "a payload module names one subscription" do
      assert [{[:subscription, :pong], message}] =
               errors(
                 @valid_join <>
                   "subscription :ping, payload: Example.Protocol.Ping\nsubscription :pong, payload: Example.Protocol.Ping",
                 namespace: Example.Protocol
               )

      assert message ==
               "Example.Protocol.Ping is already the payload of :ping: a payload's module names its event, so no two subscriptions share one"
    end

    test "phx_ is reserved for both directions" do
      assert [
               {[:operation, :phx_leave], ":phx_leave starts with phx_, which Phoenix reserves"},
               {[:subscription, :phx_reply],
                ":phx_reply starts with phx_, which Phoenix reserves"}
             ] =
               errors(
                 @valid_join <>
                   """
                   operation :phx_leave
                   subscription :phx_reply, payload: Example.Protocol.Ping
                   def phx_leave(nil, _c, s), do: {:noreply, s}
                   """,
                 namespace: Example.Protocol
               )
    end
  end

  describe "handlers" do
    test "a default handler must be defined" do
      assert [{[:operation, :ping], message}] = errors(@valid_join <> "operation :ping")
      assert message =~ ".Channel.ping/3 isn't a public function"
    end

    test "a handler must be public" do
      assert [{[:operation, :ping], message}] =
               errors(@valid_join <> "operation :ping\ndefp ping(nil, _c, s), do: {:noreply, s}")

      assert message =~ "ping/3 isn't a public function"
    end

    test "a handler must have arity 3" do
      assert [{[:join], message}] =
               errors("join :join_channel\ndef join_channel(_t, s), do: {:ok, s}")

      assert message =~ "join_channel/3 isn't a public function"
    end

    test "a remote handler must exist" do
      assert [
               {[:operation, :leave],
                "the handler Example.RoomActions.part/3 isn't a public function"}
             ] =
               errors(@valid_join <> "operation :leave, handler: {Example.RoomActions, :part}")
    end

    test "an event that isn't a function name needs a handler" do
      assert [{[:operation, :"new-msg"], message}] =
               errors(@valid_join <> ~s(operation :"new-msg"))

      assert message =~ ~s(:"new-msg" isn't a valid function name; set handler:)
    end

    for callback <- [:handle_out, :handle_call] do
      test "an event named after the #{callback}/3 callback needs a handler" do
        assert [{[:operation, unquote(callback)], message}] =
                 errors(@valid_join <> "operation #{inspect(unquote(callback))}")

        assert message =~ "#{unquote(callback)}/3 is a Phoenix.Channel callback; set handler:"
      end
    end
  end

  describe "schemas" do
    test "every schema module defines json_schema/0" do
      assert [{[:operation, :ping], message} | _build_error] =
               errors(
                 @valid_join <>
                   "operation :ping, payload: Example.Opaque\ndef ping(_p, _c, s), do: {:noreply, s}",
                 namespace: Example
               )

      assert message == "Example.Opaque isn't a schema module: it must define json_schema/0"
    end

    test "every reached schema sits under the namespace" do
      assert errors(@valid_join <> "subscription :message, payload: Example.Protocol.Message",
               namespace: Example.Protocol.Tick
             ) == [
               {[:subscription, :message],
                "Example.Protocol.Message isn't under the channel's schema_namespace Example.Protocol.Tick"},
               {[:subscription, :message],
                "Example.Protocol.Author isn't under the channel's schema_namespace Example.Protocol.Tick"}
             ]
    end

    test "every reached tuple is strict" do
      assert [{[:subscription, :frame], message}] =
               errors(@valid_join <> "subscription :frame, payload: NS.Frame",
                 schemas: """
                 defmodule NS.Event do
                   def json_schema, do: %{type: :array, prefixItems: [%{type: :integer}, %{type: :string}]}
                 end

                 defmodule NS.Frame do
                   use JSV.Schema
                   defschema events: array_of(NS.Event)
                 end
                 """
               )

      assert message =~
               "prefixItems must use the strict form built by OaskitChannels.Schema.tuple/1"

      assert message =~ "minItems: 2"
    end

    test "no schema carries JSV's mistaken title" do
      assert [{[:operation, :key], message}] =
               errors(
                 @valid_join <>
                   "operation :key, payload: NS.Key\ndef key(_p, _c, s), do: {:noreply, s}",
                 schemas: """
                 defmodule NS do
                   use JSV.Schema
                   defschema Key, code: string()
                 end
                 """
               )

      assert message =~ ~s(a schema is titled "JSV.Key")
    end

    test "every schema body builds" do
      assert [{[:operation, :frame], message}] =
               errors(
                 @valid_join <>
                   "operation :frame, payload: NS.Frame\ndef frame(_p, _c, s), do: {:noreply, s}",
                 as: "BuildFailure",
                 schemas: """
                 defmodule NS.Frame do
                   def json_schema, do: %{type: :array, items: [%{type: :integer}]}
                 end
                 """
               )

      frame = inspect(Module.concat(__MODULE__, "BuildFailure.Frame"))
      assert message =~ "#{frame} doesn't build: "
      assert message =~ "invalid_sub_schema"
    end

    test "no schema uses const" do
      assert [{[:subscription, :ack], message}] =
               errors(@valid_join <> "subscription :ack, payload: NS.Ack",
                 schemas: """
                 defmodule NS.Ack do
                   use JSV.Schema
                   defschema ok: %{const: true}
                 end
                 """
               )

      assert message =~ "a schema uses const, which the client generates as a runtime value"
    end

    test "an inbound payload is never an empty object" do
      assert [{[:operation, :leave], message}] =
               errors(
                 @valid_join <>
                   "operation :leave, payload: NS.Leave\ndef leave(_p, _c, s), do: {:noreply, s}",
                 schemas: """
                 defmodule NS.Leave do
                   use JSV.Schema
                   defschema []
                 end
                 """
               )

      assert message =~ "is an empty object: an event without a payload leaves payload out"
    end

    test "a subscription's payload is a struct" do
      assert [{[:subscription, :beat], message}] =
               errors(@valid_join <> "subscription :beat, payload: Example.Protocol.Tick.Beat",
                 namespace: Example.Protocol
               )

      assert message ==
               "Example.Protocol.Tick.Beat isn't a struct: a subscription's payload is a defschema module, whose struct names its event; send a tuple as a field of one"
    end

    test "a reference to the host spec's components needs the channel's spec" do
      assert [{[:subscription, :story], message}] =
               errors(@valid_join <> "subscription :story, payload: NS.Story",
                 schemas: @story
               )

      assert message ==
               ~s("#/components/schemas/Writer" references the host spec's components; name that spec with the channel's spec option)
    end

    test "an inbound payload never references the host spec's components" do
      assert [{[:operation, :publish], message}] =
               errors(
                 @valid_join <>
                   """
                   operation :publish, payload: NS.Story
                   subscription :story, payload: NS.Story
                   def publish(_p, _c, s), do: {:noreply, s}
                   """,
                 schemas: @story,
                 spec: Example.ApiSpec
               )

      assert message ==
               ~s(an inbound payload reaches "#/components/schemas/Writer", but payloads are cast without Example.ApiSpec; reference the spec's components only from replies and subscriptions)
    end

    test "replies and subscriptions may reference the spec's components, which skip the standalone build" do
      assert errors(
               @valid_join <>
                 """
                 operation :latest, replies: [ok: NS.Story]
                 subscription :story, payload: NS.Story
                 def latest(nil, _c, s), do: {:noreply, s}
                 """,
               schemas: @story,
               spec: Example.ApiSpec
             ) == []
    end

    test "two modules never share a component name" do
      assert [{[:subscription, :frame], message}] =
               errors(@valid_join <> "subscription :frame, payload: NS.Frame",
                 schemas: """
                 defmodule NS.FrameEvent do
                   use JSV.Schema
                   defschema kind: string()
                 end

                 defmodule NS.Frame.Event do
                   use JSV.Schema
                   defschema kind: string()
                 end

                 defmodule NS.Frame do
                   use JSV.Schema
                   defschema one: NS.FrameEvent, other: NS.Frame.Event
                 end
                 """
               )

      assert message =~ "all get the component name FixtureFrameEvent; rename one of them"
    end
  end

  test "the channel section is required" do
    channel = Module.concat(__MODULE__, "WithoutSection")

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{inspect(channel)} do
        use OaskitChannels.Channel

        join :join_channel
        subscription :tick, payload: Example.Protocol.Tick

        def join_channel(_topic, nil, socket), do: {:ok, socket}
      end
      """)
    end)

    dsl = channel.spark_dsl_config()

    assert [%DslError{path: [:channel], message: message}] =
             for(
               verifier <- OaskitChannels.Dsl.verifiers(),
               {:error, errors} <- [verifier.verify(dsl)],
               error <- List.wrap(errors),
               do: error
             )

    assert message =~ "a channel needs a `channel do ... end` section"
  end

  test "schema_prefix must be a capitalised name" do
    assert_raise DslError, ~r/schema_prefix must start with a capital letter/, fn ->
      Code.compile_string("""
      defmodule OaskitChannels.VerifiersTest.LowercasePrefix do
        use OaskitChannels.Channel

        channel do
          schema_namespace Example.Protocol
          schema_prefix "room"
        end
      end
      """)
    end
  end

  test "an error points at its declaration's line" do
    {channel, source} = fixture(@valid_join <> "operation :ping", [])
    debug_info = Code.get_compiler_option(:debug_info)
    Code.put_compiler_option(:debug_info, true)

    try do
      ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source) end)
    after
      Code.put_compiler_option(:debug_info, debug_info)
    end

    assert {:error, [%DslError{location: location}]} =
             OaskitChannels.Verifiers.Handlers.verify(channel.spark_dsl_config())

    assert :erl_anno.line(location) == 13
  end

  test "a verifier error is a compile warning, which --warnings-as-errors fails on" do
    {_channel, source} = fixture("operation :ping", [])
    stderr = ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source) end)

    assert stderr =~ "(Spark.Error.DslError)"
    assert stderr =~ "join"
    assert stderr =~ "ping/3 isn't a public function"
  end

  test "a missing remote handler is an undefined function the compiler reports" do
    {_channel, source} =
      fixture(@valid_join <> "operation :leave, handler: {Example.RoomActions, :part}", [])

    stderr = ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source) end)

    assert stderr =~ "Example.RoomActions.part/3 is undefined or private"
  end

  describe "callbacks" do
    for {body, refusal} <- [
          {"def join(_topic, _payload, socket), do: {:ok, socket}",
           "join/3 is generated from the DSL"},
          {"def handle_in(_event, _payload, socket), do: {:noreply, socket}",
           "handle_in/3 is generated from the DSL"},
          {"def handle_out(_event, _payload, socket), do: {:noreply, socket}",
           "handle_out/3 is generated from the DSL"},
          {~s(intercept ["tick"]), "a channel never intercepts"},
          {"def later(ref), do: reply(ref, :ok)",
           "a reply sent later goes through OaskitChannels.reply/4"}
        ] do
      test "refuses to compile a channel that writes #{body}" do
        {_channel, source} = fixture(@valid_join <> unquote(body), [])

        assert refusal(source) =~ unquote(refusal)
      end
    end
  end

  test "the example channels verify cleanly" do
    for channel <- [Example.RoomChannel, Example.FaultyChannel, Example.NewsChannel] do
      dsl = channel.spark_dsl_config()
      assert Enum.all?(OaskitChannels.Dsl.verifiers(), &(&1.verify(dsl) == :ok))
    end
  end
end
