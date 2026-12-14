defmodule OaskitChannels.OutboundError do
  @moduledoc """
  Raised when a push or broadcast has no declaration to go out under: its topic isn't routed to
  a channel, or its payload's module isn't any subscription's. With `validate_outbound`, in dev
  and test, also raised when a reply, push or broadcast doesn't match its declaration.

  It's raised in the sender and crashes it on purpose: a mismatch between the server and the
  contract the client was generated from should be loud.
  """
  defexception [:message]
end
