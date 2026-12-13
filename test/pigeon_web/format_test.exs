defmodule PigeonWeb.FormatTest do
  use ExUnit.Case, async: true

  alias PigeonWeb.Format

  @thin " "

  test "speed keeps exactly two decimals with Ukrainian separators" do
    assert Format.speed(Decimal.new("1234.56")) == "1#{@thin}234,56 м/хв"
    assert Format.speed(Decimal.new("1000.00")) == "1#{@thin}000,00 м/хв"
    assert Format.speed(Decimal.new("999.5")) == "999,50 м/хв"
    assert Format.speed(nil) == "—"
  end

  test "distance in kilometres" do
    assert Format.distance(152_300) == "152,3 км"
    assert Format.distance(1_234_560) == "1#{@thin}234,6 км"
  end

  test "duration" do
    assert Format.duration((2 * 3600 + 14 * 60 + 5) * 1_000_000) == "2 год 14 хв 05 с"
    assert Format.duration(65 * 1_000_000) == "1 хв 05 с"
  end

  test "times are shown in club time (Kyiv), UTC in tooltips" do
    summer = ~U[2026-06-01 07:12:30Z]
    assert Format.local(summer) == "01.06.2026 10:12:30"
    assert Format.utc(summer) == "2026-06-01T07:12:30Z"
    assert Format.local(~U[2026-01-15 07:00:00Z]) == "15.01.2026 09:00:00"
  end
end
