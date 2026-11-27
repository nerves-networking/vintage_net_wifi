# SPDX-FileCopyrightText: 2025 Jonatan Männchen <jonatan@maennchen.ch>
# SPDX-FileCopyrightText: 2026 Lars Wikman
#
# SPDX-License-Identifier: Apache-2.0
#
defmodule Mix.Tasks.VintageNetWifi.Install.Docs do
  @moduledoc false

  @spec short_doc() :: String.t()
  def short_doc() do
    "Installs vintage_net_wifi in your Nerves project."
  end

  @spec example() :: String.t()
  def example() do
    "mix igniter.install vintage_net_wifi --regulatory-domain US"
  end

  @spec long_doc() :: String.t()
  def long_doc() do
    """
    #{short_doc()}

    This adds a WiFi network interface and the WiFi regulatory domain to
    VintageNet's configuration in `config/target.exs`:

    ```elixir
    config :vintage_net,
      regulatory_domain: "00",
      config: [
        {"wlan0", %{type: VintageNetWiFi}}
      ]
    ```

    That's what new Nerves projects start with. It enables WiFi without any
    networks to connect to. Configuration that's already there is kept.

    If the project doesn't have a `config/target.exs`, the configuration is
    written to `config/config.exs`.

    SSIDs and passphrases aren't written to the project. Set them on the device
    with `VintageNetWiFi.quick_configure/2`.

    ## Example

    ```bash
    #{example()}
    ```

    ## Options

    * `--wifi-ifname` - The name of the WiFi network interface. Defaults to
      `wlan0`.
    * `--regulatory-domain` - The ISO 3166-1 alpha-2 country code for where the
      device is used. E.g., `US`. When specified, it replaces a regulatory
      domain that's already configured. Otherwise `00`, the world regulatory
      domain, is written if the project doesn't have one.
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.VintageNetWifi.Install do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias VintageNet.Generator

    # Released versions of vintage_net don't have VintageNet.Generator yet
    @compile {:no_warn_undefined, Generator}

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{
        group: :vintage_net_wifi,
        example: __MODULE__.Docs.example(),
        schema: [wifi_ifname: :string, regulatory_domain: :string],
        defaults: [wifi_ifname: "wlan0"]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      ifname = igniter.args.options[:wifi_ifname]
      domain = igniter.args.options[:regulatory_domain]
      domain = domain && String.upcase(domain)

      cond do
        not Code.ensure_loaded?(Generator) ->
          Igniter.add_issue(
            igniter,
            "vintage_net_wifi: update vintage_net to a version that has VintageNet.Generator"
          )

        not (ifname =~ ~r/\A[A-Za-z0-9_.-]{1,15}\z/) ->
          Igniter.add_issue(
            igniter,
            "vintage_net_wifi: invalid --wifi-ifname #{inspect(ifname)}. Pass a name like wlan0."
          )

        domain != nil and not (domain =~ ~r/\A([A-Z]{2}|00)\z/) ->
          Igniter.add_issue(
            igniter,
            "vintage_net_wifi: invalid --regulatory-domain #{inspect(domain)}. " <>
              "Pass a 2-letter country code like US or 00 for the world."
          )

        true ->
          install(igniter, ifname, domain)
      end
    end

    defp install(igniter, ifname, domain) do
      path = "config/#{Generator.config_file(igniter)}"
      before = content(igniter, path)

      igniter =
        igniter
        |> Generator.add_regulatory_domain(domain || "00", overwrite?: domain != nil)
        |> Generator.add_interface(ifname, %{type: VintageNetWiFi})

      if content(igniter, path) == before do
        igniter
      else
        Igniter.add_notice(igniter, """
        vintage_net_wifi: WiFi was set up in #{path}. Check that
        `regulatory_domain` is the 2-letter country code for where the device is
        used. "00" works everywhere, but with fewer channels and less power.

        Configure networks on the device with `VintageNetWiFi.quick_configure/2`
        rather than in the project.
        """)
      end
    end

    defp content(igniter, path) do
      case Rewrite.source(igniter.rewrite, path) do
        {:ok, source} -> Rewrite.Source.get(source, :content)
        _ -> nil
      end
    end
  end
else
  defmodule Mix.Tasks.VintageNetWifi.Install do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'vintage_net_wifi.install' requires igniter. Please install igniter and try again.

      For more information, see: https://igniter.hexdocs.pm/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
