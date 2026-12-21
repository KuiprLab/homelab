let
  constants = import ./flake/_constants.nix;
in {
  image = "ghcr.io/techarohq/anubis:v1.28.2@sha256:5fcbce70ee6168be5b226d19bec90111d0acd0daf13028fa06b044cf3ebbbd5f";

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
