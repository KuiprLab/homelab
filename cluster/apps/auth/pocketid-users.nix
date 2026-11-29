{lib, ...}: let
  instance =
    /*
    yaml
    */
    ''
      apiVersion: pocketid.internal/v1alpha1
      kind: PocketIDInstance
      metadata:
        name: pocket-id
        namespace: auth
      spec:
        # v0.16.3 has no apiUrl: url is the API base, and only a metrics label.
        external:
          url: http://pocket-id.auth.svc.cluster.local:1411
          apiKeySecretRef:
            name: pocket-id-static-api-key
            key: STATIC_API_KEY
    '';

  groups = [
    {
      name = "admin";
      friendlyName = "Administrators";
    }
    {
      name = "users";
      friendlyName = "Users";
    }
  ];

  users = [
    {
      username = "daniel";
      email = "daniel.inama02@gmail.com";
      firstName = "Daniel";
      admin = true;
      groups = ["admin"];
    }
    {
      username = "alice";
      email = "alice@kuipr.de";
      firstName = "Alice";
      admin = false;
      groups = ["users"];
    }
  ];

  mkUser = u:
  /*
  yaml
  */
  ''
    apiVersion: pocketid.internal/v1alpha1
    kind: PocketIDUser
    metadata:
      name: ${u.username}
      namespace: auth
    spec:
      username:
        value: ${u.username}
      email:
        value: ${u.email}
      firstName:
        value: ${u.firstName}
      admin: ${lib.boolToString u.admin}
  '';

  mkGroup = g: let
    members =
      lib.concatMapStringsSep "\n" (u: "      - name: ${u.username}")
      (lib.filter (u: lib.elem g.name u.groups) users);
  in
    /*
    yaml
    */
    ''
      apiVersion: pocketid.internal/v1alpha1
      kind: PocketIDUserGroup
      metadata:
        name: ${g.name}
        namespace: auth
      spec:
        name: ${g.name}
        friendlyName: ${g.friendlyName}
        users:
          userRefs:
    ''
    + members
    + "\n";

  documents = [instance] ++ map mkUser users ++ map mkGroup groups;
in {
  # Users and groups are CRs of the pocket-id operator, which reconciles them on
  # the existing instance through its API.
  flake.k8sFiles = {
    pocket-id-operator = builtins.readFile ./_pocketid-operator/install.yaml;
    pocket-id-identities = lib.concatStringsSep "---\n" documents;
  };

  flake.k8sModules.pocket-id-static-api-key = _: {
    kubernetes.resources.onePasswordItems.pocket-id-static-api-key = {
      metadata.namespace = "auth";
      spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/f3q7f7o6tlypyk2tlxlnodaknu";
    };
  };
}
