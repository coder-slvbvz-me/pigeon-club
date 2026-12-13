defmodule Pigeon.Scoring.Result do
  @moduledoc """
  Full scoring outcome of one race. The API returns only `ranked` in the
  protocol format (`Pigeon.Scoring.to_protocol/1`); the UI shows everything.
  """

  @typedoc """
  Why a bird is not ranked:
    * `:no_arrival` — no arrival after the release (yet);
    * `:unverified_clock` — its first arrival after the release fell in a
      segment after a power cut that has no clock check;
    * `:no_distance` — `distances_m` has no distance for its loft.
  """
  @type reason :: :no_arrival | :unverified_clock | :no_distance

  @type t :: %__MODULE__{
          race_id: String.t(),
          release_at: DateTime.t(),
          ranked: [map()],
          unranked: [map()],
          not_entered: [map()],
          anomalies: [tuple()]
        }

  defstruct [:race_id, :release_at, ranked: [], unranked: [], not_entered: [], anomalies: []]
end
