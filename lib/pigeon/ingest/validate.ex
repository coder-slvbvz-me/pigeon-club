defmodule Pigeon.Ingest.Validate do
  @moduledoc """
  Validates a decoded protocol event (string keys, as parsed from JSON) and
  turns it into attributes for the Ash resources.

  Pure functions: no database. Returns `{:ok, type, attrs}` or
  `{:error, [message]}` with every problem found, so a sender sees all
  mistakes at once.
  """

  # seq is stored as bigint
  @max_seq 9_223_372_036_854_775_807
  @max_string 128
  @max_entries 10_000

  @types ~w(race arrival power_on clock_check ring_replaced)

  @spec validate(map()) :: {:ok, atom(), map()} | {:error, [String.t()]}
  def validate(%{"type" => type} = event) when type in @types do
    type = String.to_existing_atom(type)

    case fields(type, event) do
      {attrs, []} -> {:ok, type, attrs}
      {_, errors} -> {:error, Enum.reverse(errors)}
    end
  end

  def validate(%{"type" => type}) when is_binary(type),
    do: {:error, ["unknown type #{shown(type)}, expected one of: #{Enum.join(@types, ", ")}"]}

  def validate(event) when is_map(event), do: {:error, ["type is required"]}
  def validate(_), do: {:error, ["event must be a JSON object"]}

  # -- per type ---------------------------------------------------------------

  defp fields(:race, e) do
    {%{}, []}
    |> string(e, "race_id", :race_id)
    |> time(e, "release_at", :release_at)
    |> distances(e)
    |> entries(e)
  end

  defp fields(:arrival, e) do
    {%{type: :arrival}, []}
    |> timer(e)
    |> string(e, "race_id", :race_id)
    |> string(e, "ring", :ring)
  end

  defp fields(:power_on, e), do: timer({%{type: :power_on}, []}, e)

  defp fields(:clock_check, e) do
    {%{type: :clock_check}, []}
    |> timer(e)
    |> time(e, "true_time", :true_time)
  end

  defp fields(:ring_replaced, e) do
    acc =
      {%{}, []}
      |> string(e, "old_ring", :old_ring)
      |> string(e, "new_ring", :new_ring)

    case acc do
      {%{old_ring: same, new_ring: same}, errors} ->
        {elem(acc, 0), ["new_ring must differ from old_ring" | errors]}

      _ ->
        acc
    end
  end

  defp timer(acc, e) do
    acc
    |> string(e, "timer_id", :timer_id)
    |> seq(e)
    |> time(e, "clock", :clock)
  end

  # -- field checks -----------------------------------------------------------

  defp string({attrs, errors}, e, key, attr) do
    case Map.get(e, key) do
      v when is_binary(v) and v != "" and byte_size(v) <= @max_string ->
        {Map.put(attrs, attr, v), errors}

      v when is_binary(v) and v != "" ->
        {attrs, ["#{key} is longer than #{@max_string} bytes" | errors]}

      nil ->
        {attrs, ["#{key} is required" | errors]}

      _ ->
        {attrs, ["#{key} must be a non-empty string" | errors]}
    end
  end

  defp seq({attrs, errors}, e) do
    case Map.get(e, "seq") do
      v when is_integer(v) and v > @max_seq ->
        {attrs, ["seq is too large (max #{@max_seq})" | errors]}

      v when is_integer(v) and v >= 0 ->
        {Map.put(attrs, :seq, v), errors}

      nil ->
        {attrs, ["seq is required" | errors]}

      _ ->
        {attrs, ["seq must be a non-negative integer" | errors]}
    end
  end

  defp time({attrs, errors}, e, key, attr) do
    case parse_time(Map.get(e, key)) do
      {:ok, dt} ->
        {Map.put(attrs, attr, dt), errors}

      :missing ->
        {attrs, ["#{key} is required" | errors]}

      :error ->
        {attrs, ["#{key} must be an ISO 8601 UTC time, e.g. 2026-06-01T07:12:30Z" | errors]}
    end
  end

  @doc "Parses an ISO 8601 time with a zero UTC offset."
  @spec parse_time(term()) :: {:ok, DateTime.t()} | :missing | :error
  def parse_time(nil), do: :missing

  def parse_time(v) when is_binary(v) do
    case DateTime.from_iso8601(v) do
      {:ok, dt, 0} -> {:ok, to_usec(dt)}
      _ -> :error
    end
  end

  def parse_time(_), do: :error

  defp to_usec(%DateTime{microsecond: {us, _}} = dt), do: %{dt | microsecond: {us, 6}}

  defp distances({attrs, errors}, e) do
    case Map.get(e, "distances_m") do
      m when is_map(m) and map_size(m) > @max_entries ->
        {attrs, ["distances_m has more than #{@max_entries} lofts" | errors]}

      m when is_map(m) and map_size(m) > 0 ->
        bad =
          m
          |> Enum.reject(fn {k, v} -> valid_key?(k) and is_number(v) and v > 0 end)
          |> Enum.map(fn {k, _} -> k end)

        if bad == [],
          do: {Map.put(attrs, :distances_m, m), errors},
          else: {attrs, [bad_distances(bad) | errors]}

      nil ->
        {attrs, ["distances_m is required" | errors]}

      _ ->
        {attrs, ["distances_m must be a non-empty object of loft_id => metres" | errors]}
    end
  end

  defp entries({attrs, errors}, e) do
    case parse_entries(Map.get(e, "entries")) do
      {:ok, parsed} -> {Map.put(attrs, :entries, parsed), errors}
      {:error, message} -> {attrs, [message | errors]}
    end
  end

  defp bad_distances(bad) do
    shown = bad |> Enum.take(5) |> Enum.map_join(", ", &shown/1)
    more = if length(bad) > 5, do: " and #{length(bad) - 5} more", else: ""
    "distances_m must map loft_id to a positive number of metres (bad: #{shown}#{more})"
  end

  # Values from the request are echoed in errors at most this long, so a
  # large invalid event does not make a large response.
  defp shown(value) do
    text = inspect(value, printable_limit: 64, limit: 5)
    if byte_size(text) > 80, do: binary_part(text, 0, 77) <> "...", else: text
  end

  defp parse_entries(nil), do: {:error, "entries is required"}

  defp parse_entries(list) when not is_list(list) or list == [],
    do: {:error, "entries must be a non-empty list"}

  defp parse_entries(list) when length(list) > @max_entries,
    do: {:error, "entries has more than #{@max_entries} items"}

  defp parse_entries(list) do
    parsed = Enum.map(list, &entry/1)

    cond do
      Enum.any?(parsed, &(&1 == :error)) ->
        {:error, "entries must be objects with non-empty string ring and loft_id"}

      parsed |> Enum.map(& &1.ring) |> Enum.uniq() |> length() != length(parsed) ->
        {:error, "entries contain the same ring more than once"}

      true ->
        {:ok, parsed}
    end
  end

  defp entry(%{"ring" => ring, "loft_id" => loft}) do
    if valid_key?(ring) and valid_key?(loft), do: %{ring: ring, loft_id: loft}, else: :error
  end

  defp entry(_), do: :error

  defp valid_key?(v), do: is_binary(v) and v != "" and byte_size(v) <= @max_string
end
