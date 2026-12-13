defmodule PigeonWeb.Format do
  @moduledoc """
  How numbers and times are shown in the UI (.claude/docs/DESIGN.md §4):
  Ukrainian number format, club-local time with the UTC value in a tooltip.
  """

  @zone "Europe/Kyiv"
  # narrow no-break space as the thousands separator
  @thin " "

  @doc "`1 234,56 м/хв` — exactly two decimals, the value the API returns."
  def speed(nil), do: "—"
  def speed(%Decimal{} = d), do: number(Decimal.to_string(d, :normal), 2) <> " м/хв"
  def speed(f) when is_number(f), do: speed(Decimal.from_float(f * 1.0))

  @doc "`152,3 км`"
  def distance(nil), do: "—"

  def distance(metres) when is_number(metres) do
    km = Decimal.div(Decimal.new("#{metres}"), 1000) |> Decimal.round(1, :half_up)
    number(Decimal.to_string(km, :normal), 1) <> " км"
  end

  @doc "`120 000` — an integer with thousands separators."
  def integer(n) when is_integer(n),
    do: n |> Integer.to_string() |> number(0) |> String.trim_trailing(",")

  @doc "`7 200` or `7 200,5` — seconds of a duration given in microseconds."
  def seconds(microseconds) when is_integer(microseconds) do
    string =
      microseconds |> Decimal.div(1_000_000) |> Decimal.normalize() |> Decimal.to_string(:normal)

    string |> number(decimals(string)) |> String.trim_trailing(",")
  end

  defp decimals(string) do
    case String.split(string, ".") do
      [_, frac] -> String.length(frac)
      _ -> 0
    end
  end

  @doc """
  Clock correction: `+ 9 648 дн 09:00:00` or `− 00:00:02,5`. A reset clock
  starts in 2000, so the correction is usually decades.
  """
  def offset(microseconds) when is_integer(microseconds) do
    sign = if microseconds < 0, do: "− ", else: "+ "
    us = abs(microseconds)
    s = div(us, 1_000_000)
    frac = rem(us, 1_000_000)
    {days, s} = {div(s, 86_400), rem(s, 86_400)}
    pad = &String.pad_leading(Integer.to_string(&1), 2, "0")
    hms = "#{pad.(div(s, 3600))}:#{pad.(div(rem(s, 3600), 60))}:#{pad.(rem(s, 60))}"

    hms =
      if frac == 0,
        do: hms,
        else: hms <> "," <> String.trim_trailing(String.pad_leading("#{frac}", 6, "0"), "0")

    sign <> if(days > 0, do: integer(days) <> " дн " <> hms, else: hms)
  end

  @doc "`2 год 14 хв 05 с`"
  def duration(nil), do: "—"

  def duration(microseconds) when is_integer(microseconds) do
    s = div(microseconds, 1_000_000)
    {h, m, sec} = {div(s, 3600), div(rem(s, 3600), 60), rem(s, 60)}
    pad = &String.pad_leading(Integer.to_string(&1), 2, "0")

    if h > 0,
      do: "#{h} год #{pad.(m)} хв #{pad.(sec)} с",
      else: "#{m} хв #{pad.(sec)} с"
  end

  @doc "`4:12:39` — a duration for table columns; `duration/1` spells it out."
  def hms(nil), do: "—"

  def hms(microseconds) when is_integer(microseconds) do
    s = div(microseconds, 1_000_000)
    pad = &String.pad_leading(Integer.to_string(&1), 2, "0")
    "#{div(s, 3600)}:#{pad.(div(rem(s, 3600), 60))}:#{pad.(rem(s, 60))}"
  end

  @doc ~S"""
  Ukrainian plural: `plural(3, "подія", "події", "подій")` → `"події"`.
  """
  def plural(n, one, few, many) do
    case {rem(n, 10), rem(n, 100)} do
      {1, r} when r != 11 -> one
      {d, r} when d in 2..4 and r not in 12..14 -> few
      _ -> many
    end
  end

  @doc "`01.06.2026 10:12:30` in club time."
  def local(nil), do: "—"

  def local(%DateTime{} = dt) do
    dt |> DateTime.shift_zone!(@zone) |> Calendar.strftime("%d.%m.%Y %H:%M:%S")
  end

  @doc "`10:12:30` in club time."
  def local_time(%DateTime{} = dt),
    do: dt |> DateTime.shift_zone!(@zone) |> Calendar.strftime("%H:%M:%S")

  @doc "ISO 8601 UTC, for tooltips."
  def utc(nil), do: ""
  def utc(%DateTime{} = dt), do: dt |> DateTime.truncate(:millisecond) |> DateTime.to_iso8601()

  @doc "Raw clock reading of a timer (not true time), shown as recorded."
  def clock(%DateTime{} = dt), do: Calendar.strftime(dt, "%d.%m.%Y %H:%M:%S")

  defp number(string, decimals) do
    {int, frac} =
      case String.split(string, ".") do
        [i] -> {i, ""}
        [i, f] -> {i, f}
      end

    {sign, int} =
      if String.starts_with?(int, "-"), do: {"-", String.slice(int, 1..-1//1)}, else: {"", int}

    grouped =
      int
      |> String.reverse()
      |> String.graphemes()
      |> Enum.chunk_every(3)
      |> Enum.map_join(@thin, &Enum.join/1)
      |> String.reverse()

    sign <> grouped <> "," <> String.pad_trailing(frac, decimals, "0")
  end
end
