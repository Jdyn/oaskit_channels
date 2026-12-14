defmodule Example.Endpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :oaskit_channels

  socket "/socket", Example.Socket, websocket: true, longpoll: false
end

defmodule Example.EmptyEndpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :oaskit_channels
end

defmodule Example.MisroutedEndpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :oaskit_channels

  socket "/socket", Example.MisroutedSocket, websocket: true, longpoll: false
end

defmodule Example.SharedEndpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :oaskit_channels

  socket "/socket", Example.SharedSocket, websocket: true, longpoll: false
  socket "/other", Example.Socket, websocket: true, longpoll: false
end

defmodule Example.NewsEndpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :oaskit_channels

  socket "/socket", Example.NewsSocket, websocket: true, longpoll: false
end
