defmodule OaskitChannels.HostSpecTest do
  use ExUnit.Case, async: true
  use OaskitChannels.Test

  alias Example.Protocol.Story
  alias OaskitChannels.OutboundError

  @endpoint Example.NewsEndpoint
  @moduletag :capture_log
  @story %Story{headline: "Launch", writer: %{name: "ada"}}
  @invalid %Story{headline: "Launch", writer: %{name: "ada", desk: "sports"}}

  defp join_news(story) do
    {:ok, _reply, socket} =
      Example.NewsSocket
      |> socket("reader", %{story: story})
      |> subscribe_and_join(Example.NewsChannel, "news:reader")

    socket
  end

  defp crash(event) do
    Process.flag(:trap_exit, true)
    socket = join_news(@invalid)
    pid = socket.channel_pid
    ref = push(socket, event, %{})

    assert_receive {:EXIT, ^pid, {%OutboundError{message: message}, _stacktrace}}
    refute_reply ref, _status, _payload, 0
    refute_push "story", _payload, 0
    message
  end

  test "a push that matches the spec's components passes" do
    socket = join_news(@story)
    push(socket, "announce", %{})

    assert assert_push_spec(socket, "story") == @story
  end

  test "a reply that matches the spec's components passes" do
    ref = push(join_news(@story), "latest", %{})

    assert assert_reply_spec(ref, :ok) == @story
  end

  test "a push that breaks a referenced component raises" do
    message = crash("announce")

    assert message =~ ~s(Example.NewsChannel's "story" push doesn't match its schema)
    assert message =~ "#/components/schemas/Writer"
  end

  test "a reply that breaks a referenced component raises" do
    message = crash("latest")

    assert message =~ ~s(Example.NewsChannel's :ok reply to "latest" doesn't match its schema)
    assert message =~ "#/components/schemas/Writer"
  end
end
