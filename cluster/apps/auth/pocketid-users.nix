{lib, ...}: let
  # One static file serves both envs, so url stays the cluster address.
  instance = {
    apiVersion = "pocketid.internal/v1alpha1";
    kind = "PocketIDInstance";
    metadata = {
      name = "pocket-id";
      namespace = "auth";
    };
    spec.external = {
      url = "http://pocket-id.auth.svc.cluster.local:1411";
      apiKeySecretRef = {
        name = "pocket-id-static-api-key";
        key = "STATIC_API_KEY";
      };
    };
  };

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

  mkUser = u: {
    apiVersion = "pocketid.internal/v1alpha1";
    kind = "PocketIDUser";
    metadata = {
      name = u.username;
      namespace = "auth";
    };
    spec = {
      username.value = u.username;
      email.value = u.email;
      firstName.value = u.firstName;
      inherit (u) admin;
    };
  };

  mkGroup = g: {
    apiVersion = "pocketid.internal/v1alpha1";
    kind = "PocketIDUserGroup";
    metadata = {
      inherit (g) name;
      namespace = "auth";
    };
    spec = {
      inherit (g) name friendlyName;
      users.userRefs = map (u: {name = u.username;}) (lib.filter (u: lib.elem g.name u.groups) users);
    };
  };

  documents = [instance] ++ map mkUser users ++ map mkGroup groups;
in {
  # Users and groups are CRs of the pocket-id operator, which reconciles them on
  # the existing instance through its API.
  flake.k8sDocs.pocket-id-identities = documents;

  flake.k8sModules.pocket-id-static-api-key = _: {
    kubernetes.resources.onePasswordItems.pocket-id-static-api-key = {
      metadata.namespace = "auth";
      spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/f3q7f7o6tlypyk2tlxlnodaknu";
    };
  };
}
