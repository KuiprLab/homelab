# Imported into every render: types whose CRDs the cluster already ships.
{...}: {
  kubernetes.customTypes = [
    {
      group = "onepassword.com";
      version = "v1";
      kind = "OnePasswordItem";
      attrName = "onePasswordItems";
    }
    {
      group = "pocketid.internal";
      version = "v1alpha1";
      kind = "PocketIDOIDCClient";
      attrName = "pocketIDOIDCClients";
    }
  ];
}
