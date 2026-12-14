_: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
in {
  virtualisation.oci-containers.containers.netbird-dashboard = {
    image = "docker.io/netbirdio/dashboard:v2.102.0@sha256:f79208323a215842f1404a6dac848543c42067d199d42a83caf1e59761a3a9dc";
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
