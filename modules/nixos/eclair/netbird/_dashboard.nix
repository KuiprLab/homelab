_: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
in {
  virtualisation.oci-containers.containers.netbird-dashboard = {
    image = "docker.io/netbirdio/dashboard:v2.102.1@sha256:23d194ab330009269f4448fe910e9984fbb7c1f3d4d868abd882a55f4bb9761a";
    environment = {
      NETBIRD_MGMT_API_ENDPOINT = "https://${domain}";
      NETBIRD_MGMT_GRPC_API_ENDPOINT = "https://${domain}";
      AUTH_AUDIENCE = "netbird-dashboard";
      AUTH_CLIENT_ID = "netbird-dashboard";
      AUTH_CLIENT_SECRET = "";
      AUTH_AUTHORITY = "https://${domain}/oauth2";
      USE_AUTH0 = "false";
      AUTH_SUPPORTED_SCOPES = "openid profile email groups";
      NB_MCP_ENABLED = "true";
      AUTH_REDIRECT_URI = "/nb-auth";
      AUTH_SILENT_REDIRECT_URI = "/nb-silent-auth";
      NGINX_SSL_PORT = "443";
      LETSENCRYPT_DOMAIN = "none";
    };
    extraOptions = ["--memory=96m"];
    log-driver = "journald";
  };
}
