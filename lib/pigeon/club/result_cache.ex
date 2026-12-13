defmodule Pigeon.Club.ResultCache do
  @moduledoc """
  Caches computed race results between events.

  Results are computed on read (ARCH §4): any accepted event (a late
  `clock_check`, a ring replacement) may change any race, so every
  accepted event invalidates the whole cache. The race list and bird pages
  then reuse results instead of recomputing every race on every refresh.

  Correctness under concurrency, without locks:

    * the cache has a *generation*; `invalidate/0` bumps it;
    * an entry stores the generation read *before* its result was computed
      and is served only while that generation is current;
    * `Pigeon.Ingest` calls `invalidate/0` after commit and before it
      answers `202`, so a client never reads a result older than the event
      it just sent, and a result computed while an event was being written
      is never served after that event.

  Disabled in tests by default (`config :pigeon, :results_cache, false`):
  sandboxed tests reuse race ids, and each test rolls its data back.
  """
  use GenServer

  @table __MODULE__

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    :ets.insert(@table, {:generation, 0})
    {:ok, nil}
  end

  @doc "The cached value for `race_id`, or `compute.()` stored for later."
  def fetch(race_id, compute) do
    if enabled?() do
      generation = generation()

      case :ets.lookup(@table, {:race, race_id}) do
        [{_, ^generation, value}] ->
          value

        _ ->
          value = compute.()
          :ets.insert(@table, {{:race, race_id}, generation, value})
          value
      end
    else
      compute.()
    end
  end

  @doc "Forget everything: call after any event that changed facts."
  def invalidate do
    if enabled?() do
      :ets.update_counter(@table, :generation, 1)
      :ets.match_delete(@table, {{:race, :_}, :_, :_})
    end

    :ok
  end

  defp generation, do: :ets.lookup_element(@table, :generation, 2)

  defp enabled?,
    do: Application.get_env(:pigeon, :results_cache, true) and :ets.whereis(@table) != :undefined
end
