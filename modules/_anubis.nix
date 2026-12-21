let
  constants = import ./flake/_constants.nix;
in {
  image = "ghcr.io/techarohq/anubis:v1.29.1@sha256:077444e53e9b6b92ed8c6a71074b5327911109a6a8e1c87b57aa8ef03919f76d";

  # Gatus probes and alerts must reach the app, not stop at a challenge page.
  policy = ''
    bots:
      - import: (data)/meta/default-config.yaml
      - name: gatus-health-probes
        user_agent_regex: "(?i)gatus"
        action: ALLOW
    status_codes:
      CHALLENGE: 200
      DENY: 403
    store:
      backend: memory
      parameters: {}
    honeypot:
      enabled: true
      implementation: naive
  '';

  inherit constants;
}
