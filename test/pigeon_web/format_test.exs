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
    assert Format.hms((2 * 3600 + 14 * 60 + 5) * 1_000_000) == "2:14:05"
  end

  test "Ukrainian plurals" do
    forms =
      for n <- [1, 2, 5, 11, 12, 21, 22, 25, 111, 1733],
          do: Format.plural(n, "подія", "події", "подій")

    assert forms ==
             ~w(подія події подій подій подій подія події подій подій події)
  end

  test "times are shown in club time (Kyiv), UTC in tooltips" do
    summer = ~U[2026-06-01 07:12:30Z]
    assert Format.local(summer) == "01.06.2026 10:12:30"
    assert Format.utc(summer) == "2026-06-01T07:12:30Z"
    assert Format.local(~U[2026-01-15 07:00:00Z]) == "15.01.2026 09:00:00"
  end

  test "clock offset" do
    assert Format.offset((9648 * 24 + 9) * 3600 * 1_000_000) == "+ 9#{@thin}648 дн 09:00:00"
    assert Format.offset(-2_500_000) == "− 00:00:02,5"
    assert Format.offset(0) == "+ 00:00:00"
  end

  test "integers and seconds" do
    assert Format.integer(120_000) == "120#{@thin}000"
    assert Format.seconds(7_200_000_000) == "7#{@thin}200"
    assert Format.seconds(7_200_500_000) == "7#{@thin}200,5"
  end
end
