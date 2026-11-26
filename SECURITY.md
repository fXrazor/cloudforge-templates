# Security

Please report a problem with a template or the release process privately, through GitHub's
**Report a vulnerability** button on this repository's Security tab, not in a public issue.

What CloudForge checks before it uses anything from this repository:

- `index.json` must be signed by the key in `keys/official.pub`, which is compiled into
  CloudForge. An unsigned, re-signed or edited index is refused.
- Each package's size and SHA-256 must match the signed index, and every file inside must match
  the digests in its manifest.
- Packages are uncompressed ZIPs with no links, no encryption, no absolute or `..` paths and no
  Windows reserved names.
- The Terraform is scanned again on the user's computer for provisioners, external programs, web
  requests during plan, unpinned modules, files outside the template and secret-looking literals.

Nothing is run when a template is browsed, downloaded or added to a project.
