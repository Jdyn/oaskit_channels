defmodule OaskitChannels.Test.SpecError do
  @moduledoc """
  Raised by the `OaskitChannels.Test` assertions when a message doesn't match its declaration.
  The message names the channel, the event, the status, JSV's errors and the payload.
  """
  defexception [:message]
end
