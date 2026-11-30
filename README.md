# CloudForge templates

Terraform templates for [CloudForge](https://github.com/fXrazor/CloudForge) Infrastructure Studio's
Template Library. Each template is plain HCL plus an optional Studio layout, packaged so CloudForge
can check it before it is used.

CloudForge ships its own built-in templates and works fully offline. This repository is the
**online catalogue**: CloudForge downloads `index.json` from the latest release, checks its
signature, and offers the templates in it. Nothing in a template runs by itself. CloudForge never
runs `init`, `plan` or `apply` when you browse or add a template.

## What a release contains

| File | What it is |
| --- | --- |
| `index.json` | Every template and version with its download URL, size and SHA-256. |
| `index.json.sig` | A [minisign](https://jedisct1.github.io/minisign/) signature of `index.json` (legacy `-l` format), made with the key in [`keys/official.pub`](keys/). |
| `<id>-<version>.cftemplate.zip` | One package per template: an uncompressed ZIP with `cloudforge-template.json`, `terraform/*.tf`, `layout.json`, `parameters.schema.json`, `README.md` and `LICENSE`. |

CloudForge refuses an index whose signature does not verify, a package whose size or digest does
not match the index, and a package that breaks any of the rules below.

## Layout

```
templates/<provider>/<name>/
  cloudforge-template.json   the manifest you write (the packer adds file digests and contents)
  terraform/*.tf             the Terraform; versions.tf pins provider versions
  layout.json                optional Studio layout, keyed by Terraform address
  parameters.schema.json     optional form for the template's variables
  README.md                  what it builds and why
  LICENSE                    the template's licence text
catalogue.json               catalogue name, featured templates and their order
schemas/                     JSON Schemas, copied from CloudForge docs/protocol/schemas/templates
tools/cftemplate.py          checks, packs and indexes templates (Python 3.10+, standard library)
```

## Working on templates

```
python tools/cftemplate.py check                 # check every template
python -m unittest discover -s tools             # test the tool
python tools/cftemplate.py build --out dist --base-url https://example.invalid/
```

`pip install jsonschema` adds the JSON Schema check, which CI always runs. See
[CONTRIBUTING.md](CONTRIBUTING.md) for the rules every template must follow.

## Checks on every pull request

- `cftemplate.py check`: manifest fields, provider constraints that match `versions.tf`, layout
  and parameter names, no provisioners, no `data "external"` or `data "http"`, no local or unpinned
  modules, no files read from outside the template, no secret-looking literals.
- `terraform fmt -check` and `terraform validate` for each template.
- A [Trivy](https://trivy.dev/) misconfiguration scan. High and critical findings fail the build.

## Releases

Pushing a tag named `catalogue-vX.Y.Z` builds every package, writes `index.json`, signs it, checks
the signature exactly as CloudForge will, and publishes the release. A template version that was
published once never changes: if its files change, its `version` must go up.

## Licence

MIT, see [LICENSE](LICENSE). Each template also carries its own `LICENSE` file.
