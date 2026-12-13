defmodule Pigeon.Scoring.Rings do
  @moduledoc """
  Maps the ring a timer saw to the ring the bird was entered with (spec 006).

  A bird that lost its ring gets a new one and its owner reports
  `old_ring -> new_ring`, possibly late or never. Replacements form a graph
  `new -> old`; following it backwards from the observed ring reaches the
  entered ring. Replacement order and duplicates do not matter.
  """

  @type graph :: %{String.t() => [String.t()]}
  @type reason :: :not_entered | :ambiguous | :cycle

  @spec build([%{old_ring: String.t(), new_ring: String.t()}]) :: graph()
  def build(replacements) do
    replacements
    |> Enum.uniq()
    |> Enum.group_by(& &1.new_ring, & &1.old_ring)
  end

  @doc """
  Resolves `ring` against the set of entered rings.

  Returns `{:ok, entered_ring}` or `{:error, reason}`:
    * `:not_entered` — no path to an entered ring (bird not in the race, or
      the replacement was never reported);
    * `:ambiguous` — a ring replaced two different old rings;
    * `:cycle` — replacements loop back.
  """
  @spec resolve(graph(), String.t(), MapSet.t()) :: {:ok, String.t()} | {:error, reason()}
  def resolve(graph, ring, entered), do: walk(graph, ring, entered, MapSet.new())

  defp walk(graph, ring, entered, seen) do
    cond do
      MapSet.member?(entered, ring) ->
        {:ok, ring}

      MapSet.member?(seen, ring) ->
        {:error, :cycle}

      true ->
        case Map.get(graph, ring, []) do
          [] -> {:error, :not_entered}
          [old] -> walk(graph, old, entered, MapSet.put(seen, ring))
          [_ | _] -> {:error, :ambiguous}
        end
    end
  end

  @doc """
  Like `resolve/3`, but also reports when `ring` is itself an entered ring
  *and* a replacement of another entered bird: the timer cannot tell the
  two birds apart, so the arrival is attributed to neither.
  """
  @spec resolve_entry(graph(), String.t(), MapSet.t()) ::
          {:ok, String.t()} | {:error, reason() | :ring_conflict}
  def resolve_entry(graph, ring, entered) do
    direct? = MapSet.member?(entered, ring)

    via_chain =
      case Map.get(graph, ring, []) do
        [old] -> resolve(graph, old, entered)
        _ -> {:error, :not_entered}
      end

    case {direct?, via_chain} do
      {true, {:ok, other}} when other != ring -> {:error, :ring_conflict}
      {true, _} -> {:ok, ring}
      {false, _} -> resolve(graph, ring, entered)
    end
  end

  @doc """
  The rings from `ring` back to the entered ring `entry`, both included:
  `["UA-902", "UA-901", "UA-1"]`. Call only after `resolve_entry/3` returned
  `{:ok, entry}`.
  """
  @spec chain(graph(), String.t(), String.t()) :: [String.t()]
  def chain(_graph, entry, entry), do: [entry]
  def chain(graph, ring, entry), do: [ring | chain(graph, hd(Map.fetch!(graph, ring)), entry)]

  @doc """
  The bird's first ring: follows replacements back (`new -> old`) as long as
  there is exactly one old ring. One bird keeps one identity across races
  even when it was entered with its new ring later (spec 013). On a branch
  or a cycle it stops at the last unambiguous ring.
  """
  @spec root(graph(), String.t()) :: String.t()
  def root(graph, ring), do: root(graph, ring, MapSet.new([ring]))

  defp root(graph, ring, seen) do
    case Map.get(graph, ring, []) do
      [old] ->
        if MapSet.member?(seen, old), do: ring, else: root(graph, old, MapSet.put(seen, old))

      _ ->
        ring
    end
  end

  @doc """
  Anomalies in the replacement graph:

    * `{:branching, old_ring, [new_ring]}` — one ring replaced by several;
    * `{:merge, new_ring, [old_ring]}` — one new ring reported for several
      birds, its arrivals cannot be attributed;
    * `{:cycle, [ring]}` — replacements loop back.
  """
  @spec anomalies([map()]) :: [tuple()]
  def anomalies(replacements) do
    replacements = Enum.uniq(replacements)
    graph = build(replacements)

    branching =
      replacements
      |> Enum.group_by(& &1.old_ring, & &1.new_ring)
      |> Enum.filter(fn {_, news} -> length(news) > 1 end)
      |> Enum.map(fn {old, news} -> {:branching, old, Enum.sort(news)} end)

    merges =
      graph
      |> Enum.filter(fn {_, olds} -> length(olds) > 1 end)
      |> Enum.map(fn {new, olds} -> {:merge, new, Enum.sort(olds)} end)

    cycles =
      graph
      |> Map.keys()
      |> Enum.map(&cycle_from(graph, &1, [&1]))
      |> Enum.reject(&is_nil/1)
      |> Enum.map(&Enum.sort/1)
      |> Enum.uniq()
      |> Enum.map(&{:cycle, &1})

    Enum.sort(branching) ++ Enum.sort(merges) ++ Enum.sort(cycles)
  end

  # Follows single-old edges from `start`; returns the rings of the loop if
  # the walk comes back to `start`.
  defp cycle_from(graph, start, [ring | _] = path) do
    case Map.get(graph, ring, []) do
      [^start] -> Enum.reverse(path)
      [old] -> if old in path, do: nil, else: cycle_from(graph, start, [old | path])
      _ -> nil
    end
  end

  @doc "Rings mentioned by an anomaly."
  def anomaly_rings({:branching, old, news}), do: [old | news]
  def anomaly_rings({:merge, new, olds}), do: [new | olds]
  def anomaly_rings({:cycle, rings}), do: rings
end
