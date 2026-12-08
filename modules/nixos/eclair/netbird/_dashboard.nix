_: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
in {
  virtualisation.oci-containers.containers.netbird-dashboard = {
    image = "docker.io/netbirdio/dashboard:v2.101.0@sha256:4ffc76afda0c0d8cf4de9cea50a293b4760e139d59c43f8a8080920eea307bd1";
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
