defmodule Pigeon.Club do
  @moduledoc """
  Ash domain of the pigeon club: facts received from the event protocol
  (races, entries, timer events, ring replacements) and the raw event log.
  """
  use Ash.Domain, otp_app: :pigeon

  resources do
  end
end
