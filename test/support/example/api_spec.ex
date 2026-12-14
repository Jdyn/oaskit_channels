defmodule Example.ApiSpec do
  @moduledoc false
  use Oaskit

  @writer %{
    "type" => "object",
    "properties" => %{"name" => %{"type" => "string"}},
    "required" => ["name"],
    "additionalProperties" => false
  }

  @impl Oaskit
  def spec do
    OaskitChannels.Spec.merge!(
      %{
        "openapi" => "3.1.0",
        "info" => %{"title" => "Example", "version" => "1.0.0"},
        "paths" => %{},
        "components" => %{"schemas" => %{"Writer" => @writer}}
      },
      Example.NewsEndpoint
    )
  end
end
