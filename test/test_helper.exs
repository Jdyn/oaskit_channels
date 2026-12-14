{:ok, _supervisor} =
  Supervisor.start_link(
    [{Phoenix.PubSub, name: Example.PubSub}, Example.Endpoint, Example.NewsEndpoint],
    strategy: :one_for_one
  )

ExUnit.start(assert_receive_timeout: 5_000)
