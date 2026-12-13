defmodule PigeonWeb.HealthControllerTest do
  use PigeonWeb.ConnCase, async: true

  test "GET /health reports ok when the database answers", %{conn: conn} do
    assert conn |> get(~p"/health") |> json_response(200) == %{"status" => "ok"}
  end

  test "GET / redirects to the UI", %{conn: conn} do
    assert redirected_to(get(conn, ~p"/")) == "/ui/races"
  end
end
