# Signing keys

`official.pub` is the minisign public key CloudForge trusts for `index.json`. It is public on
purpose: anyone can check a release with

    minisign -Vm index.json -x index.json.sig -p keys/official.pub

The secret key is never committed. It lives only in the repository secret `MINISIGN_SECRET_KEY`
and in the maintainer's offline backup. See [CONTRIBUTING.md](../CONTRIBUTING.md#signing-key).
