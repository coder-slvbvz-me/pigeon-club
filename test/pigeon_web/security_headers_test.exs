defmodule PigeonWeb.SecurityHeadersTest do
  use PigeonWeb.ConnCase, async: false

  test "pages send a CSP whose nonce is on the inline script", %{conn: conn} do
    conn = get(conn, ~p"/ui/races")
    html = html_response(conn, 200)
    [csp] = get_resp_header(conn, "content-security-policy")

    [_, nonce] = Regex.run(~r/'nonce-([^']+)'/, csp)
    assert html =~ ~s(<script nonce="#{nonce}">)
    assert csp =~ "frame-ancestors 'none'"
    assert csp =~ "object-src 'none'"
    refute csp =~ "unsafe-eval"

    # framing is forbidden by frame-ancestors above
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
  end

  test "the nonce changes with every request", %{conn: conn} do
    [a] = conn |> get(~p"/ui/races") |> get_resp_header("content-security-policy")
    [b] = build_conn() |> get(~p"/ui/races") |> get_resp_header("content-security-policy")
    assert a != b
  end
end
