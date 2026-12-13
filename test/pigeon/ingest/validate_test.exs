defmodule Pigeon.Ingest.ValidateTest do
  use ExUnit.Case, async: true

  alias Pigeon.Ingest.Validate

  @race %{
    "type" => "race",
    "race_id" => "R1",
    "release_at" => "2026-06-01T07:00:00Z",
    "entries" => [%{"ring" => "UA-1", "loft_id" => "L1"}],
    "distances_m" => %{"L1" => 120_000}
  }
  @arrival %{
    "type" => "arrival",
    "timer_id" => "T1",
    "seq" => 3,
    "race_id" => "R1",
    "ring" => "UA-1",
    "clock" => "2026-06-01T08:12:30Z"
  }

  test "valid events of every type" do
    assert {:ok, :race, %{race_id: "R1", entries: [%{ring: "UA-1", loft_id: "L1"}]}} =
             Validate.validate(@race)

    assert {:ok, :arrival, %{type: :arrival, seq: 3, clock: %DateTime{}}} =
             Validate.validate(@arrival)

    assert {:ok, :power_on, _} =
             Validate.validate(%{
               "type" => "power_on",
               "timer_id" => "T1",
               "seq" => 0,
               "clock" => "2000-01-01T00:00:00Z"
             })

    assert {:ok, :clock_check, %{true_time: %DateTime{}}} =
             Validate.validate(%{
               "type" => "clock_check",
               "timer_id" => "T1",
               "seq" => 5,
               "clock" => "2000-01-01T01:00:00Z",
               "true_time" => "2026-06-01T09:00:00Z"
             })

    assert {:ok, :ring_replaced, %{old_ring: "A", new_ring: "B"}} =
             Validate.validate(%{"type" => "ring_replaced", "old_ring" => "A", "new_ring" => "B"})
  end

  test "times keep sub-second precision and require UTC" do
    assert {:ok, :arrival, %{clock: clock}} =
             Validate.validate(%{@arrival | "clock" => "2026-06-01T08:12:30.250Z"})

    assert clock == ~U[2026-06-01 08:12:30.250000Z]

    assert {:error, [msg]} =
             Validate.validate(%{@arrival | "clock" => "2026-06-01T08:12:30+02:00"})

    assert msg =~ "clock must be an ISO 8601 UTC time"
    assert {:error, _} = Validate.validate(%{@arrival | "clock" => "yesterday"})
    assert {:error, _} = Validate.validate(%{@arrival | "clock" => 1_717_225_950})
  end

  test "reports every missing field at once" do
    assert {:error, errors} = Validate.validate(%{"type" => "arrival"})

    assert errors == [
             "timer_id is required",
             "seq is required",
             "clock is required",
             "race_id is required",
             "ring is required"
           ]
  end

  test "rejects unknown type, missing type and non-objects" do
    assert {:error, [msg]} = Validate.validate(%{"type" => "landing"})
    assert msg =~ "unknown type"
    assert {:error, ["type is required"]} = Validate.validate(%{})
    assert {:error, ["event must be a JSON object"]} = Validate.validate([1, 2])
  end

  test "seq must be a non-negative integer" do
    for bad <- [-1, 1.5, "3"] do
      assert {:error, ["seq must be a non-negative integer"]} =
               Validate.validate(%{@arrival | "seq" => bad})
    end
  end

  test "seq must fit a bigint" do
    max = 9_223_372_036_854_775_807
    assert {:ok, :arrival, %{seq: ^max}} = Validate.validate(%{@arrival | "seq" => max})

    assert {:error, ["seq is too large (max " <> _]} =
             Validate.validate(%{@arrival | "seq" => max + 1})
  end

  test "race: entries and distances are checked" do
    assert {:error, [_]} = Validate.validate(%{@race | "entries" => []})
    assert {:error, [_]} = Validate.validate(%{@race | "entries" => [%{"ring" => "UA-1"}]})

    dup = [%{"ring" => "UA-1", "loft_id" => "L1"}, %{"ring" => "UA-1", "loft_id" => "L2"}]

    assert {:error, ["entries contain the same ring more than once"]} =
             Validate.validate(%{@race | "entries" => dup})

    assert {:error, [msg]} = Validate.validate(%{@race | "distances_m" => %{"L1" => 0}})
    assert msg =~ "positive number"
    assert {:error, [_]} = Validate.validate(%{@race | "distances_m" => %{"L1" => "far"}})
    assert {:error, [_]} = Validate.validate(%{@race | "distances_m" => []})
  end

  test "strings are length-limited" do
    long = String.duplicate("x", 129)
    assert {:error, [msg]} = Validate.validate(%{@arrival | "ring" => long})
    assert msg =~ "longer than"
  end

  test "ring replacement must change the ring" do
    assert {:error, ["new_ring must differ from old_ring"]} =
             Validate.validate(%{"type" => "ring_replaced", "old_ring" => "A", "new_ring" => "A"})
  end

  test "errors echo request values only briefly" do
    {:error, [msg]} = Validate.validate(%{"type" => String.duplicate("x", 100_000)})
    assert byte_size(msg) < 200

    lofts = Map.new(1..20, &{"L#{&1}", -1})
    {:error, [msg]} = Validate.validate(%{@race | "distances_m" => lofts})
    assert msg =~ "and 15 more"
  end

  test "distances_m is limited like entries" do
    lofts = Map.new(1..10_001, &{"L#{&1}", 1000})

    assert {:error, ["distances_m has more than 10000 lofts"]} =
             Validate.validate(%{@race | "distances_m" => lofts})
  end
end
