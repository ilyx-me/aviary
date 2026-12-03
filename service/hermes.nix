{
  config,
  inputs,
  pkgs,
  ...
}:

{
  config = {

    containers.hermes = {
      autoStart = true;
      ephemeral = true;
      privateUsers = "pick";

      config = { ... }: {

        _module.args = { inherit inputs; };
        imports = [
          inputs.hermes-agent.nixosModules.default
        ];

        nixpkgs.overlays = [ inputs.hermes-agent.overlays.default ];

        system.stateVersion = config.system.nixos.release;

        environment = {
          enableAllTerminfo = true;
          systemPackages = with pkgs; [
            git
            mcp-nixos
          ];
        };

        services.hermes-agent = {
          enable = true;
          addToSystemPackages = true;
          #package = pkgs.hermes-agent.override {
          #  extraPythonPackages = [ pkgs.python312Packages.ddgs ];
          #};
          settings = {
            model ={
              default = "qwen3.8:27b";
              provider = "custom";
              base_url = "http://localhost:11434/v1";
              context_length = "97280";
            };
            web.backend = "ddgs";
          };
          mcpServers = {
            mcp-nixos = {
              command = "mcp-nixos";
            };
          };
          extraPythonPackages = [
            /*
            (pkgs.python312Packages.buildPythonPackage {
              pname = "ddgs";
              version = "9.15.0";
              src = pkgs.fetchFromGithub {
                owner = "deedy5";
                repo = "ddgs";
                rev = "v9.15.0";
                hash = "0cxz4ppcala5kzwkhfqc0ng7nqjg26lv9aflcfsgvk19pcyx80aa";
              };
              format = "pyproject";
              #build-system = [ pkgs.python312Packages.setuptools ];
            })
            */
          ];
        };
      };
    };
  };
}
