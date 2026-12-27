# Contributing a template

Community publishing is not open in v1. Templates are added by the CloudForge maintainers, but the
rules are written down so they are easy to review.

## Rules

1. **One folder per template**: `templates/<provider>/<name>/`. The `id` in the manifest is
   `<publisher>.<provider>.<name>`, for example `cloudforge.azure.hub-spoke`.
2. **Pin provider versions in `terraform/versions.tf`** and copy the same constraint into
   `compatibility.providers` in the manifest. The check fails if they differ. Only declare a range
   you have tested; CloudForge's reference version is AzureRM 5.14.0.
3. **No secrets.** Passwords, keys and tokens are `variable` blocks with `sensitive = true`. Never
   write them as literal strings.
4. **Nothing that runs code or reaches out on its own**: no `provisioner` blocks, no
   `data "external"`, no `data "http"`.
5. **Modules** come from the Terraform Registry with an exact `version = "1.2.3"`, or from Git
   pinned to a full 40-character commit (`?ref=<sha>`). Local module folders are not supported yet.
6. **Files** read with `file()` or `templatefile()` must live inside the template, through
   `"${path.module}/..."`.
7. **`layout.json`** keys are Terraform addresses (`azurerm_virtual_network.main`), so the layout
   follows the HCL. Every key must exist in the Terraform.
8. **`parameters.schema.json`** property names must be Terraform variables.
9. **Every template has a `README.md` and a `LICENSE`.** Templates in this repository are MIT.
10. **Use LF line endings.** Digests are computed over the exact bytes.
11. **Leave `files` and the computed `contents` fields out of the manifest.** The packer writes
    `files`, `contents.resourceCount`, `resourceTypes`, `terraformFiles` and `outputs`.
12. **Versions are immutable.** If any file in a published template changes, raise its `version`
    (SemVer: patch for fixes, minor for additions, major for breaking changes such as renamed
    resources or variables).
13. **Costs** may be mentioned in the README as the author's notes only. CloudForge does not show
    live prices.
14. **The difficulty must match the rubric**, which the check enforces (counting `resource` blocks,
    so a `for_each` block counts once):

    | Level | `difficulty` | Resources | `scope` | Also needs |
    |---|---|---|---|---|
    | Basic | `beginner` | 2-10 | `resource` | at most one network |
    | Intermediate | `intermediate` | 12-40 | `workload` | |
    | Advanced | `advanced` | 40-150 | `platform` or `organisation` | logging, and either two or more networks with a firewall or cross-network link, or a policy resource |

15. **Every parameter explains itself.** In `parameters.schema.json` each property has a
    `description` (what it is for), `x-cloudforge-help` (where to find the value or how to choose
    one) and an `examples` entry. A property with no default also has
    `x-cloudforge-why-required`. The wizard shows all of them next to the field, and the README's
    "Values you need" section repeats the required ones.
16. **Terraform 1.10 or later.** Set `required_version = ">= 1.10.0"` so templates can use ephemeral
    resources and write-only arguments for secrets.
17. **A template explains itself to somebody who does not know the cloud.** In `learning`, `plain.like`
    is one comparison from daily life, `plain.steps` is what happens in order, and `notes` says for
    each important block why it is there. Everyday words, short sentences. What a type of block is
    in general comes from CloudForge's dictionary
    (`extensions/cloudforge/src/learning/plainWords` in cloudforge-code); a type that is missing
    there needs one line in it.

## Adding a template

1. Copy a template of the same level and provider (for example `templates/azure/key-vault/` for
   Basic) and edit it.
2. Run `python tools/cftemplate.py check templates/<provider>/<name>`.
3. Run `terraform -chdir=templates/<provider>/<name>/terraform init -backend=false` and
   `terraform validate`.
4. Add the id to `catalogue.json` `order` (and `featured` if it should be on the front page).
5. Open a pull request. CI runs every check, including Trivy.

## Signing key

The release workflow signs `index.json` with minisign in the legacy format (`-l`), which is the
format CloudForge verifies.

One-time setup, done by a maintainer on their own computer, never in CI logs or chat:

1. Install minisign (Windows: the official release from
   <https://github.com/jedisct1/minisign/releases>, or `scoop install minisign`).
2. Generate a key without a password, because CI cannot type one:
   `minisign -G -W -p official.pub -s official.key`
3. Add the whole contents of `official.key` as the repository secret `MINISIGN_SECRET_KEY`
   (Settings, Secrets and variables, Actions). Keep an offline backup. While Actions is off, keep
   the local file too, because releases are signed on the PC (see "Publishing from your PC").
4. Commit `official.pub` as `keys/official.pub`, and give the same public key to CloudForge so it
   is compiled into `OFFICIAL_PUBLIC_KEYS`.

To rotate the key, add the new public key to CloudForge first, release CloudForge, then switch
the secret and `keys/official.pub` here.

## Publishing from your PC

GitHub Actions is turned off on this account, so `release.yml` does not run when a tag is pushed.
Until it is back, a maintainer publishes each release from the computer that holds the signing
key. The current key (id `49FACDBBB0546EAC`) lives in `%USERPROFILE%\.cloudforge-keys` on the
maintainer's PC; keep an offline backup of `official.key`. Never print, open or copy the secret
key: only pass its path to `minisign -S`.

These are the same steps the workflow runs, in PowerShell, with `X.Y.Z` the new version:

```powershell
git clone -c core.autocrlf=false https://github.com/fXrazor/cloudforge-templates.git Z:\CFStage\cftemplates-X.Y.Z
Set-Location Z:\CFStage\cftemplates-X.Y.Z
python -m venv .venv; .\.venv\Scripts\python -m pip install "jsonschema==4.23.0"
# The last published index, so the build refuses to change a version that is already out.
gh release download --repo fXrazor/cloudforge-templates --pattern index.json --output previous.json
.\.venv\Scripts\python -m unittest discover -s tools
.\.venv\Scripts\python tools/cftemplate.py build --out dist --base-url https://github.com/fXrazor/cloudforge-templates/releases/download/catalogue-vX.Y.Z --previous previous.json
$now = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
minisign -S -l -s "$env:USERPROFILE\.cloudforge-keys\official.key" -m dist\index.json -x dist\index.json.sig -t "cloudforge-templates catalogue-vX.Y.Z $now"
.\.venv\Scripts\python tools/cftemplate.py verify-signature dist/index.json dist/index.json.sig keys/official.pub
minisign -Vm dist\index.json -x dist\index.json.sig -p keys\official.pub
$files = (Get-ChildItem dist -File).FullName
gh release create catalogue-vX.Y.Z @files --repo fXrazor/cloudforge-templates --target (git rev-parse HEAD) --title "Template catalogue X.Y.Z" --notes "Signed with minisign key 49FACDBBB0546EAC."
```

For the very first release there was no earlier index, so `previous.json` was an empty file.
Publish a normal release, not a draft or prerelease: CloudForge reads
`releases/latest/download/index.json`. Release history: `catalogue-v0.1.0`, 1 December 2026,
30 templates.
