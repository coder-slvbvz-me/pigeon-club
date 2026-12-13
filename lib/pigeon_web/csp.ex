defmodule PigeonWeb.CSP do
  @moduledoc """
  Content-Security-Policy for the browser pipeline. Scripts run only from
  our own origin or with the per-request nonce (the inline theme script in
  the root layout must run before the first paint). Styles allow inline
  attributes: LiveView transitions set `style`. Data URIs are needed for
  the icon masks.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    nonce = 18 |> :crypto.strong_rand_bytes() |> Base.encode64()

    policy =
      Enum.join(
        [
          "default-src 'self'",
          "script-src 'self' 'nonce-#{nonce}'",
          "style-src 'self' 'unsafe-inline'",
          "img-src 'self' data:",
          "font-src 'self' data:",
          "connect-src 'self'",
          "object-src 'none'",
          "base-uri 'self'",
          "form-action 'self'",
          "frame-ancestors 'none'"
        ],
        "; "
      )

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header("content-security-policy", policy)
  end
end
