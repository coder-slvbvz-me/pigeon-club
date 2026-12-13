import Config

config :ash,
  policies: [show_policy_breakdowns?: true],
  # generated, local dev/test only, not a secret
  keyset_signing_secret: "EtjwsGkgMT8pA2YyCkEKm9hYRj/OYqDI8VIHRIaFSfs",
  disable_async?: true

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :pigeon, Pigeon.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  # Overrides the fields above when set (e.g. inside docker compose)
  url: System.get_env("DATABASE_URL"),
  database: "pigeon_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :pigeon, PigeonWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  # generated, local dev/test only, not a secret
  secret_key_base: "Rl3B0gjEtJK09oGHFFIdYl6sAcdq2/vFqsOqyf2Mg5AccvPwfQaEh2+UYo+tJHtn",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# LiveViews refresh immediately after an event in tests
config :pigeon, :ui_refresh_debounce_ms, 0

# Sandboxed tests reuse race ids and roll data back: no result cache
config :pigeon, :results_cache, false
