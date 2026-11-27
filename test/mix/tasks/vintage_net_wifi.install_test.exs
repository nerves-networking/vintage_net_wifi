# SPDX-FileCopyrightText: 2025 Jonatan Männchen <jonatan@maennchen.ch>
# SPDX-FileCopyrightText: 2026 Lars Wikman
#
# SPDX-License-Identifier: Apache-2.0
#
defmodule Mix.Tasks.VintageNetWifi.InstallTest do
  use ExUnit.Case, async: true

  import Igniter.Test

  # config/target.exs from `mix nerves.new`
  @nerves_new_config """
  import Config

  # Configure the network using vintage_net
  #
  # Update regulatory_domain to your 2-letter country code E.g., "US"
  #
  # See https://github.com/nerves-networking/vintage_net for more information
  config :vintage_net,
    regulatory_domain: "00",
    config: [
      {"usb0", %{type: VintageNetDirect}},
      {"eth0",
       %{
         type: VintageNetEthernet,
         ipv4: %{method: :dhcp}
       }},
      {"wlan0", %{type: VintageNetWiFi}}
    ]
  """

  defp nerves_project(target_exs \\ "import Config\n") do
    test_project(files: %{"config/target.exs" => target_exs})
  end

  defp install(igniter, argv \\ []) do
    Igniter.compose_task(igniter, "vintage_net_wifi.install", argv)
  end

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  test "adds wlan0 and the world regulatory domain to config/target.exs" do
    igniter =
      nerves_project()
      |> install()
      |> assert_has_patch("config/target.exs", """
      + |config :vintage_net, regulatory_domain: "00", config: [{"wlan0", %{type: VintageNetWiFi}}]
      """)
      |> assert_unchanged("config/config.exs")
      |> assert_has_notice(&(&1 =~ "WiFi was set up in config/target.exs"))

    assert length(igniter.notices) == 1
    assert igniter.issues == []
    assert igniter.warnings == []
  end

  test "falls back to config/config.exs" do
    test_project()
    |> install()
    |> assert_creates("config/config.exs", """
    import Config
    config :vintage_net, regulatory_domain: "00", config: [{"wlan0", %{type: VintageNetWiFi}}]
    """)
    |> refute_creates("config/target.exs")
    |> assert_has_notice(&(&1 =~ "WiFi was set up in config/config.exs"))
  end

  test "is idempotent" do
    for argv <- [[], ["--regulatory-domain", "US", "--wifi-ifname", "mlan0"]] do
      igniter =
        nerves_project()
        |> install(argv)
        |> apply_igniter!()
        |> install(argv)
        |> assert_unchanged()

      assert igniter.notices == []
    end
  end

  test "leaves the mix nerves.new config alone" do
    igniter = nerves_project(@nerves_new_config) |> install() |> assert_unchanged()

    assert igniter.notices == []
    assert igniter.warnings == []
  end

  test "appends to interfaces and keeps the regulatory domain" do
    igniter =
      nerves_project("""
      import Config

      config :vintage_net,
        regulatory_domain: "SE",
        config: [{"eth0", %{type: VintageNetEthernet, ipv4: %{method: :dhcp}}}]
      """)
      |> install()
      |> apply_igniter!()

    target_exs = content(igniter, "config/target.exs")
    assert target_exs =~ ~s|regulatory_domain: "SE"|
    assert target_exs =~ ~s|{"eth0", %{type: VintageNetEthernet, ipv4: %{method: :dhcp}}}|
    assert target_exs =~ ~s|{"wlan0", %{type: VintageNetWiFi}}|
  end

  test "doesn't change a wlan0 that's already configured" do
    target_exs = """
    import Config

    config :vintage_net,
      regulatory_domain: "US",
      config: [{"wlan0", %{type: VintageNetWiFi, vintage_net_wifi: %{networks: []}}}]
    """

    nerves_project(target_exs) |> install() |> assert_unchanged()
  end

  test "--wifi-ifname sets the interface name" do
    nerves_project()
    |> install(["--wifi-ifname", "mlan0"])
    |> assert_has_patch("config/target.exs", """
    + |config :vintage_net, regulatory_domain: "00", config: [{"mlan0", %{type: VintageNetWiFi}}]
    """)
  end

  test "--wifi-ifname is validated" do
    for bad <- ["", "wlan 0", "wlan/0", "averyveryverylongname", ~S(w"#{1})] do
      nerves_project()
      |> install(["--wifi-ifname", bad])
      |> assert_unchanged()
      |> assert_has_issue(&(&1 =~ "invalid --wifi-ifname"))
    end
  end

  test "--regulatory-domain is upcased and replaces the one that's configured" do
    nerves_project(@nerves_new_config)
    |> install(["--regulatory-domain", "se"])
    |> assert_has_patch("config/target.exs", """
    - |  regulatory_domain: "00",
    + |  regulatory_domain: "SE",
    """)
  end

  test "--regulatory-domain is validated" do
    for bad <- ["USA", "U", "0", ~S(U"S), ~S(#{1})] do
      nerves_project()
      |> install(["--regulatory-domain", bad])
      |> assert_unchanged()
      |> assert_has_issue(&(&1 =~ "invalid --regulatory-domain"))
    end
  end

  test "never overrides configuration in config/config.exs" do
    config_exs = """
    import Config

    config :vintage_net, regulatory_domain: "US", config: [{"wlan0", %{type: VintageNetWiFi}}]
    """

    project =
      test_project(
        files: %{"config/config.exs" => config_exs, "config/target.exs" => "import Config\n"}
      )

    igniter = project |> install() |> assert_unchanged()
    assert igniter.notices == []
    assert [_interface] = igniter.warnings

    igniter = project |> install(["--regulatory-domain", "SE"]) |> assert_unchanged()
    assert [_domain, _interface] = igniter.warnings
  end

  test "never writes network credentials" do
    igniter =
      nerves_project() |> install(["--regulatory-domain", "US"]) |> apply_igniter!()

    target_exs = content(igniter, "config/target.exs")
    refute target_exs =~ "ssid"
    refute target_exs =~ "psk"
  end
end
