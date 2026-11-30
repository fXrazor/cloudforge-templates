#!/usr/bin/env python3
"""Checks, packs and indexes CloudForge templates. Python 3.10+, standard library only.

    python tools/cftemplate.py check  [templates/...]
    python tools/cftemplate.py build  --out dist --base-url URL [--previous index.json]
    python tools/cftemplate.py verify-signature index.json index.json.sig PUBLIC_KEY

The rules mirror the CloudForge service (`service/src/templates/` in the CloudForge repo), which
checks every package again when it is downloaded:

* packages are stored-only ZIPs (no compression), at most 16 MiB, 200 entries, 2 MiB per entry;
* every file is listed in `cloudforge-template.json` with its size and SHA-256;
* `compatibility.providers` must equal the constraints in `terraform/versions.tf`;
* layout keys must be Terraform addresses and parameters must be variables;
* no provisioners, `data "external"`, `data "http"`, local or unpinned modules, files read from
  outside the template, or secret-looking literals.

Packages are reproducible: the same template folder always gives the same bytes, so a version
that did not change keeps its digest from release to release.
"""
from __future__ import annotations

import argparse
import base64
import binascii
import datetime as _dt
import hashlib
import io
import json
import pathlib
import re
import subprocess
import sys
import zipfile
from dataclasses import dataclass, field

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = "cloudforge-template.json"
MAX_PACKAGE_BYTES = 16 * 1024 * 1024
MAX_ENTRIES = 200
MAX_ENTRY_BYTES = 2 * 1024 * 1024
MAX_TERRAFORM_FILES = 16
DEFAULT_HOST = "registry.terraform.io"

PROVIDERS = {"azure", "aws", "gcp", "kubernetes"}
TEMPLATE_TYPES = {"component", "pattern", "architecture", "environment"}
DIFFICULTIES = {"beginner", "intermediate", "advanced"}
LIFECYCLES = {"experimental", "stable", "deprecated"}
SCOPES = {"resource", "workload", "platform", "organisation"}
ENVIRONMENTS = {"development", "testing", "production", "sandbox"}
PURPOSES = {"learning", "demonstration", "enterprise", "production-baseline"}
TRUSTED_NAMESPACES = {"hashicorp", "azure"}
SENSITIVE_NAMES = ("password", "secret", "client_secret", "access_key", "token", "private_key")
# Fields the packer computes. An authored manifest may leave them out.
COMPUTED_CONTENTS = ("resourceCount", "resourceTypes", "terraformFiles", "outputs")
TEMPLATE_ID = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*(?:\.[a-z0-9]+(?:-[a-z0-9]+)*)+$")
SEMVER = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z.-]+)?$")
WINDOWS_RESERVED = {"con", "prn", "aux", "nul", *(f"com{i}" for i in range(1, 10)), *(f"lpt{i}" for i in range(1, 10))}
ZIP_TIME = (1980, 1, 1, 0, 0, 0)


class CheckError(Exception):
    """A rule the template breaks. Raised with every problem found, not just the first."""

    def __init__(self, problems: list[str]):
        super().__init__("\n".join(problems))
        self.problems = problems


# --------------------------------------------------------------------------------------------
# HCL reading. Not a full parser: enough to find blocks, labels and literal string attributes
# in the well-formed files templates must contain. `terraform validate` in CI is the real
# syntax check.

def mask_comments(text: str) -> str:
    """Replaces comments with spaces (keeping newlines) and leaves strings and heredocs alone."""
    out: list[str] = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            out.append(text[i:j + 1])
            i = j + 1
        elif text.startswith("<<", i) and (m := re.match(r"<<-?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\n", text[i:])):
            end = re.compile(r"^[ \t]*" + re.escape(m.group(1)) + r"[ \t]*$", re.M)
            found = end.search(text, i + m.end())
            j = found.end() if found else n
            out.append(text[i:j])
            i = j
        elif c == "#" or text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append("".join(ch if ch == "\n" else " " for ch in text[i:j]))
            i = j
        else:
            out.append(c)
            i += 1
    return "".join(out)


@dataclass
class Block:
    ident: str
    labels: list[str]
    line: int
    body: str  # text between the braces, comments masked
    body_offset: int


BLOCK_HEAD = re.compile(r'([A-Za-z_][A-Za-z0-9_-]*)((?:\s+"[^"\n]*"|\s+[A-Za-z_][A-Za-z0-9_-]*)*)\s*\{')


def _matching_brace(text: str, open_at: int) -> int:
    depth, i, n = 0, open_at, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            i += 1
            while i < n and text[i] != '"':
                i += 2 if text[i] == "\\" else 1
        elif text.startswith("<<", i) and (m := re.match(r"<<-?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\n", text[i:])):
            end = re.compile(r"^[ \t]*" + re.escape(m.group(1)) + r"[ \t]*$", re.M).search(text, i + m.end())
            i = end.end() - 1 if end else n
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise CheckError(["unbalanced braces"])


def blocks(text: str, base_offset: int = 0, base_text: str | None = None) -> list[Block]:
    """Blocks directly inside `text` (a file or a block body), skipping attribute values."""
    found: list[Block] = []
    whole = base_text if base_text is not None else text
    i, n = 0, len(text)
    while i < n:
        # Skip to the start of the next statement.
        while i < n and text[i] in " \t\r\n":
            i += 1
        if i >= n:
            break
        m = BLOCK_HEAD.match(text, i)
        line_end = text.find("\n", i)
        line_end = n if line_end < 0 else line_end
        if m and "=" not in text[i:m.end()]:
            open_at = m.end() - 1
            close = _matching_brace(text, open_at)
            labels = [part.strip().strip('"') for part in re.findall(r'"[^"\n]*"|[A-Za-z_][A-Za-z0-9_-]*', m.group(2))]
            absolute = base_offset + i
            found.append(Block(m.group(1), labels, whole.count("\n", 0, absolute) + 1, text[open_at + 1:close], base_offset + open_at + 1))
            i = close + 1
            continue
        # An attribute: skip its value, which may span lines inside brackets or braces.
        depth, j = 0, i
        while j < n:
            c = text[j]
            if c == '"':
                j += 1
                while j < n and text[j] != '"':
                    j += 2 if text[j] == "\\" else 1
            elif text.startswith("<<", j) and (h := re.match(r"<<-?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\n", text[j:])):
                end = re.compile(r"^[ \t]*" + re.escape(h.group(1)) + r"[ \t]*$", re.M).search(text, j + h.end())
                j = end.end() - 1 if end else n
            elif c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif c == "\n" and depth <= 0:
                break
            j += 1
        i = j + 1
    return found


def string_attribute(body: str, name: str) -> str | None:
    m = re.search(r'(?m)^\s*' + re.escape(name) + r'\s*=\s*"((?:[^"\\\n]|\\.)*)"\s*$', body)
    return m.group(1) if m else None


@dataclass
class TerraformSummary:
    addresses: set[str] = field(default_factory=set)
    variables: set[str] = field(default_factory=set)
    outputs: set[str] = field(default_factory=set)
    resource_types: set[str] = field(default_factory=set)
    managed: int = 0
    duplicates: list[tuple[str, str]] = field(default_factory=list)
    providers: dict[str, str | None] = field(default_factory=dict)  # full address -> constraint
    findings: list[str] = field(default_factory=list)  # high-risk findings


def provider_address(source: str) -> str:
    parts = source.lower().split("/")
    if len(parts) == 2:
        parts = [DEFAULT_HOST, *parts]
    return "/".join(parts)


def normalize_constraint(text: str) -> str:
    return ",".join(re.sub(r"\s+", "", part) for part in text.split(","))


def _is_exact_pin(version: str | None) -> bool:
    if version is None:
        return False
    v = version.strip()
    v = v[1:].strip() if v.startswith("=") and not v.startswith("==") else v
    return "," not in v and bool(re.fullmatch(r"\d+\.\d+\.\d+", v))


def _module_problem(source: str | None, version: str | None) -> str | None:
    if source is None:
        return "MODULE_UNPINNED: module `source` must be a literal string"
    lower = source.lower()
    if lower.startswith(("./", "../")):
        return "MODULE_LOCAL_UNSUPPORTED: local module folders are not supported in template packages yet"
    if lower.startswith(("git::", "github.com/", "git@")) or ".git" in lower:
        ref = lower.split("ref=", 1)[1] if "ref=" in lower else ""
        ref = re.split(r"[&/]", ref)[0]
        return None if re.fullmatch(r"[0-9a-f]{40}", ref) else "MODULE_UNPINNED: Git module sources must pin a full commit with ?ref=<40-hex sha>"
    if "::" in lower or lower.startswith(("http://", "https://", "s3", "gcs")):
        return "MODULE_REMOTE_SOURCE: only registry modules and commit-pinned Git modules are allowed"
    return None if _is_exact_pin(version) else 'MODULE_UNPINNED: registry modules must pin an exact version, for example version = "1.2.3"'


def sensitive_literal_lines(text: str, is_json: bool) -> list[int]:
    """Same heuristic as the service: a literal string assigned to a secret-looking name."""
    lines = []
    for index, line in enumerate(text.splitlines()):
        trimmed = line.lstrip()
        if is_json:
            if not trimmed.startswith('"'):
                continue
            key, _, after = trimmed[1:].partition('"')
            after = after.lstrip()
            if not after.startswith(":"):
                continue
            value = after[1:].lstrip()
        else:
            if "=" not in trimmed:
                continue
            key, _, value = trimmed.partition("=")
            if value.startswith("=") or key.endswith(("!", "<", ">")):
                continue
            key, value = key.rstrip(), value.lstrip()
        if not key or not re.fullmatch(r"[A-Za-z0-9_-]+", key):
            continue
        if not value.startswith('"'):
            continue
        literal = value[1:]
        if literal.startswith('"') or literal.startswith("${"):
            continue
        # AWS uses this attribute to select the IMDS token policy, not to hold a token (as the service does).
        if key.lower() == "http_tokens" and literal.startswith(('required"', 'optional"')):
            continue
        if any(name in key.lower() for name in SENSITIVE_NAMES):
            lines.append(index + 1)
    return lines


def _walk_provisioners(body: str, base: int, whole: str, file: str, out: list[str]) -> None:
    for block in blocks(body, base, whole):
        if block.ident == "provisioner":
            out.append(f"{file}:{block.line}: PROVISIONER: `provisioner` runs commands when the configuration is applied")
        _walk_provisioners(block.body, block.body_offset, whole, file, out)


def summarize(files: dict[str, str]) -> TerraformSummary:
    summary = TerraformSummary()
    seen: dict[str, str] = {}
    for name in sorted(files):
        text = files[name]
        for line in sensitive_literal_lines(text, name.lower().endswith(".tf.json")):
            summary.findings.append(f"{name}:{line}: SENSITIVE_LITERAL: a value that looks like a secret is written in the file")
        if name.lower().endswith(".tf.json"):
            summary.findings.append(f"{name}: .tf.json files are not supported by this checker; write HCL")
            continue
        masked = mask_comments(text)
        for function in ("file(", "templatefile(", "filebase64(", "fileset("):
            for m in re.finditer(re.escape(function), masked):
                if m.start() > 0 and (masked[m.start() - 1].isalnum() or masked[m.start() - 1] == "_"):
                    continue
                argument = masked[m.end():].lstrip()
                leaves = argument.startswith(('"/', '"..', '"~')) or (len(argument) > 2 and argument[2] == ":")
                dynamic = not argument.startswith('"') and not argument.startswith('"${path.module}')
                if leaves or dynamic:
                    summary.findings.append(f"{name}:{masked.count(chr(10), 0, m.start()) + 1}: FILE_OUTSIDE_ROOT: `{function}` must read a file inside the template")
        for block in blocks(masked):
            address = None
            if block.ident == "resource" and len(block.labels) == 2:
                address = f"{block.labels[0]}.{block.labels[1]}"
                summary.managed += 1
                summary.resource_types.add(block.labels[0])
            elif block.ident == "data" and len(block.labels) == 2:
                address = f"data.{block.labels[0]}.{block.labels[1]}"
                if block.labels[0] in ("external", "http"):
                    code = "EXTERNAL_DATA" if block.labels[0] == "external" else "HTTP_DATA"
                    summary.findings.append(f"{name}:{block.line}: {code}: `data \"{block.labels[0]}\"` is not allowed")
            elif block.ident == "module" and len(block.labels) == 1:
                address = f"module.{block.labels[0]}"
                problem = _module_problem(string_attribute(block.body, "source"), string_attribute(block.body, "version"))
                if problem:
                    summary.findings.append(f"{name}:{block.line}: {problem}")
            elif block.ident == "variable" and len(block.labels) == 1:
                summary.variables.add(block.labels[0])
            elif block.ident == "output" and len(block.labels) == 1:
                summary.outputs.add(block.labels[0])
            elif block.ident == "terraform":
                for inner in blocks(block.body):
                    if inner.ident != "required_providers":
                        continue
                    for m in re.finditer(r"(?m)^\s*([A-Za-z_][A-Za-z0-9_-]*)\s*=\s*\{", inner.body):
                        close = _matching_brace(inner.body, m.end() - 1)
                        entry = inner.body[m.end():close]
                        source_m = re.search(r'\bsource\s*=\s*"([^"]*)"', entry)
                        version_m = re.search(r'\bversion\s*=\s*"([^"]*)"', entry)
                        source = source_m.group(1) if source_m else f"hashicorp/{m.group(1)}"
                        version = version_m.group(1) if version_m else None
                        # A plain `name = "constraint"` (legacy form) is not used by templates.
                        summary.providers[provider_address(source)] = version
            if address:
                if address in seen:
                    summary.duplicates.append((name, address))
                seen[address] = name
                summary.addresses.add(address)
            _walk_provisioners(block.body, block.body_offset, masked, name, summary.findings)
    return summary


# --------------------------------------------------------------------------------------------
# Template folders.

@dataclass
class Template:
    folder: pathlib.Path
    manifest: dict
    files: dict[str, bytes]  # package path -> bytes, manifest excluded


ALLOWED_TOP = {"layout.json", "parameters.schema.json", "README.md", "CHANGELOG.md", "LICENSE", "architecture.json"}


def allowed_path(path: str) -> bool:
    if path in ALLOWED_TOP:
        return True
    parts = path.split("/")
    if len(parts) == 2 and parts[0] == "terraform":
        return parts[1].lower().endswith((".tf", ".tf.json")) and not parts[1].startswith(".")
    if len(parts) == 2 and parts[0] == "previews":
        return parts[1].lower().endswith((".svg", ".png", ".webp")) and not parts[1].startswith(".")
    return False


def safe_entry_name(name: str) -> bool:
    if not name or len(name) > 255 or name.startswith("/") or "\\" in name or ":" in name:
        return False
    if any(ord(c) < 32 or ord(c) == 127 for c in name):
        return False
    for segment in name.split("/"):
        if segment in ("", ".", "..") or segment.endswith((".", " ")):
            return False
        if segment.split(".")[0].lower() in WINDOWS_RESERVED:
            return False
    return True


def load_template(folder: pathlib.Path) -> Template:
    manifest_path = folder / MANIFEST
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise CheckError([f"{manifest_path}: cannot read the manifest ({error})"]) from error
    files: dict[str, bytes] = {}
    problems = []
    for path in sorted(folder.rglob("*")):
        if path.is_dir() or path.name == MANIFEST:
            continue
        relative = path.relative_to(folder).as_posix()
        if path.is_symlink():
            problems.append(f"{relative}: symbolic links are not allowed")
            continue
        if not allowed_path(relative) or not safe_entry_name(relative):
            problems.append(f"{relative}: not a file a template package may contain")
            continue
        data = path.read_bytes()
        if b"\r\n" in data and not relative.startswith("previews/"):
            problems.append(f"{relative}: use LF line endings (the digest must be the same on every machine)")
        files[relative] = data
    if problems:
        raise CheckError([f"{folder}: {p}" for p in problems])
    return Template(folder, manifest, files)


def _texts(template: Template) -> dict[str, str]:
    out = {}
    for path, data in template.files.items():
        if path.startswith("terraform/"):
            try:
                out[path.split("/", 1)[1]] = data.decode("utf-8")
            except UnicodeDecodeError as error:
                raise CheckError([f"{path}: not UTF-8 text"]) from error
    return out


def _check_manifest_fields(m: dict) -> list[str]:
    p = []

    def one_of(name, allowed, required=True):
        value = m.get(name)
        if value is None and not required:
            return
        if value not in allowed:
            p.append(f"{name}: must be one of {sorted(allowed)}")

    def all_of(name, allowed, required=False):
        values = m.get(name, [])
        if not isinstance(values, list) or (required and not values) or any(v not in allowed for v in values):
            p.append(f"{name}: each value must be one of {sorted(allowed)}" + (" (at least one)" if required else ""))

    if m.get("format") != "cloudforge.template":
        p.append("format: must be `cloudforge.template`")
    if not SEMVER.match(str(m.get("schemaVersion", ""))) or str(m.get("schemaVersion")).split(".")[0] != "1":
        p.append("schemaVersion: must be 1.x.y")
    if not TEMPLATE_ID.match(str(m.get("id", ""))) or len(m.get("id", "")) > 128:
        p.append("id: use lower-case dotted segments such as cloudforge.azure.hub-spoke")
    if not SEMVER.match(str(m.get("version", ""))):
        p.append("version: use semantic versioning such as 1.2.0")
    for name, limit in (("name", 120), ("summary", 400)):
        value = m.get(name)
        if not isinstance(value, str) or not value.strip() or len(value) > limit:
            p.append(f"{name}: required, at most {limit} characters")
    one_of("templateType", TEMPLATE_TYPES)
    one_of("difficulty", DIFFICULTIES)
    one_of("lifecycle", LIFECYCLES)
    one_of("scope", SCOPES, required=False)
    all_of("providers", PROVIDERS, required=True)
    all_of("environments", ENVIRONMENTS)
    all_of("purposes", PURPOSES)
    if not m.get("categories"):
        p.append("categories: name at least one category")
    for name in ("categories", "tags", "certifications"):
        values = m.get(name, [])
        if not isinstance(values, list) or len(values) > 32 or any(not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", str(v)) or len(str(v)) > 64 for v in values):
            p.append(f"{name}: use at most 32 lower-case kebab-case values")
    if not isinstance(m.get("publisher"), dict) or not str(m["publisher"].get("name", "")).strip():
        p.append("publisher.name: required")
    if not str(m.get("license", "")).strip():
        p.append("license: required (an SPDX id such as MIT)")
    for i, reference in enumerate((m.get("source") or {}).get("references", [])):
        if not str(reference.get("url", "")).startswith("https://"):
            p.append(f"source.references[{i}].url: use an https:// link")
    compatibility = m.get("compatibility") or {}
    for engine in compatibility.get("engines") or {}:
        if engine not in ("terraform", "opentofu"):
            p.append(f"compatibility.engines.{engine}: use terraform or opentofu")
    for address in compatibility.get("providers") or {}:
        if address.count("/") != 2:
            p.append(f"compatibility.providers.{address}: use a full source address such as registry.terraform.io/hashicorp/azurerm")
    if m.get("lifecycle") == "deprecated" and not m.get("deprecation"):
        p.append("deprecation: deprecated templates must say why and name a replacement")
    if "files" in m:
        p.append("files: leave this out; the packer writes it")
    return p


def check_template(template: Template, schema_check=None) -> tuple[dict, TerraformSummary]:
    """Returns the manifest as it will be packed, or raises CheckError with every problem."""
    m = json.loads(json.dumps(template.manifest))
    problems = _check_manifest_fields(m)
    texts = _texts(template)
    if not texts:
        problems.append("terraform/: the template has no .tf files")
    if len(texts) > MAX_TERRAFORM_FILES:
        problems.append(f"terraform/: at most {MAX_TERRAFORM_FILES} Terraform files are supported")
    summary = summarize(texts)
    problems += [f"HIGH RISK {f}" for f in summary.findings]
    problems += [f"terraform/{file}: `{address}` is declared more than once" for file, address in summary.duplicates]

    # Provider constraints: the manifest must say exactly what versions.tf says.
    declared = {provider_address(k): v for k, v in (m.get("compatibility", {}).get("providers") or {}).items()}
    for address, constraint in sorted(summary.providers.items()):
        if constraint is None:
            problems.append(f"versions.tf: `{address}` has no version constraint")
        elif address not in declared:
            problems.append(f"compatibility.providers: `{address}` is required by the Terraform but missing")
        elif normalize_constraint(declared[address]) != normalize_constraint(constraint):
            problems.append(f"compatibility.providers.{address}: versions.tf says `{constraint}`")
    for address in sorted(set(declared) - set(summary.providers)):
        problems.append(f"compatibility.providers.{address}: the Terraform does not use this provider")
    for address in summary.providers:
        namespace = address.split("/")[1] if address.count("/") == 2 else ""
        if namespace not in TRUSTED_NAMESPACES:
            print(f"note: {template.folder.name} uses provider namespace `{namespace}`; it is shown to users as a warning", file=sys.stderr)

    # Layout and parameters.
    if "layout.json" in template.files:
        try:
            layout = json.loads(template.files["layout.json"])
            for address in sorted((layout.get("resources") or {}).keys()):
                if address not in summary.addresses:
                    problems.append(f"layout.json: `{address}` is not declared in the Terraform")
        except ValueError:
            problems.append("layout.json: not valid JSON")
    if "parameters.schema.json" in template.files:
        try:
            parameters = json.loads(template.files["parameters.schema.json"])
            for name in sorted((parameters.get("properties") or {}).keys()):
                if name not in summary.variables:
                    problems.append(f"parameters.schema.json: `{name}` is not a Terraform variable")
        except ValueError:
            problems.append("parameters.schema.json: not valid JSON")
    if "LICENSE" not in template.files:
        problems.append("LICENSE: every template ships its licence text")
    if "README.md" not in template.files:
        problems.append("README.md: every template needs a README")

    # Computed contents: authored values, when present, must agree.
    contents = m.setdefault("contents", {})
    computed = {
        "resourceCount": summary.managed,
        "resourceTypes": sorted(summary.resource_types),
        "terraformFiles": sorted(texts),
        "outputs": sorted(summary.outputs),
    }
    for key, value in computed.items():
        if key in contents and contents[key] != value:
            problems.append(f"contents.{key}: the Terraform gives {value!r}; remove the field or fix it")
        contents[key] = value
    for hint in (contents.get("mergeHints") or {}).get("replaceable", []):
        if hint.get("address") not in summary.addresses:
            problems.append(f"contents.mergeHints: `{hint.get('address')}` is not declared in the Terraform")

    if schema_check:
        problems += schema_check(m)
    if problems:
        raise CheckError([f"{template.folder.relative_to(ROOT) if template.folder.is_relative_to(ROOT) else template.folder}: {p}" for p in problems])
    return m, summary


# The level rubric (docs/cloudforge/TEMPLATE-LEVELS-AND-CATALOGUE.md in the vscode repo). The service
# shows a mismatch as a warning; this catalogue treats it as an error so every published template
# sits at the level it claims. Kept in step with LevelMetrics in service/src/templates/package.rs.
NETWORK_TYPES = {"azurerm_virtual_network", "aws_vpc", "google_compute_network"}
CROSS_NETWORK_TYPES = {
    "azurerm_virtual_network_peering", "azurerm_virtual_hub_connection", "aws_vpc_peering_connection",
    "aws_ec2_transit_gateway_vpc_attachment", "google_compute_network_peering", "google_compute_shared_vpc_service_project",
    "aws_vpclattice_service_network_vpc_association", "google_network_connectivity_spoke",
}
FIREWALL_TYPES = {
    "azurerm_firewall", "azurerm_web_application_firewall_policy", "azurerm_cdn_frontdoor_firewall_policy",
    "aws_networkfirewall_firewall", "aws_wafv2_web_acl", "google_compute_firewall", "google_compute_firewall_policy",
    "google_compute_security_policy", "google_compute_network_firewall_policy",
}
POLICY_TYPES = {
    "aws_organizations_policy", "aws_organizations_policy_attachment", "google_compute_security_policy",
    "google_compute_firewall_policy", "google_compute_network_firewall_policy",
    "google_access_context_manager_service_perimeter", "google_org_policy_policy", "google_organization_policy",
}
LOGGING_TYPES = {
    "azurerm_log_analytics_workspace", "azurerm_monitor_diagnostic_setting", "aws_cloudwatch_log_group", "aws_cloudtrail",
    "aws_flow_log", "google_logging_project_sink", "google_logging_organization_sink", "google_logging_folder_sink",
    "google_logging_project_bucket_config", "azurerm_sentinel_log_analytics_workspace_onboarding",
}


def level_problem(manifest: dict, summary: TerraformSummary) -> str | None:
    kinds = [a.split(".")[0] for a in summary.addresses if not a.startswith(("data.", "module."))]
    networks = sum(k in NETWORK_TYPES for k in kinds)
    links = sum(k in CROSS_NETWORK_TYPES for k in kinds)
    firewall = any(k in FIREWALL_TYPES for k in kinds)
    policy = any(k in POLICY_TYPES or k.startswith("kubernetes_network_policy") or k.endswith("_policy_assignment") for k in kinds)
    logging = any(k in LOGGING_TYPES for k in kinds)
    level, scope, n = manifest.get("difficulty"), manifest.get("scope"), summary.managed
    if level == "beginner" and (not 2 <= n <= 10 or networks > 1 or scope not in (None, "resource")):
        return f"difficulty: Basic declares 2-10 resources and at most one network in resource scope (has {n} resources, {networks} networks)"
    if level == "intermediate" and (not 12 <= n <= 40 or scope not in (None, "workload")):
        return f"difficulty: Intermediate declares 12-40 resources in workload scope (has {n})"
    if level == "advanced" and (not 40 <= n <= 150 or scope not in (None, "platform", "organisation")
                                or not (logging and ((networks >= 2 and (firewall or links > 0)) or policy))):
        return (f"difficulty: Advanced declares 40-150 resources and combines logging with inspection, connectivity or governance "
                f"(has {n} resources, {networks} networks, {links} links, firewall={firewall}, policy={policy}, logging={logging})")
    return None


def jsonschema_checker():
    """Validates against schemas/template-manifest.schema.json when `jsonschema` is installed."""
    try:
        from jsonschema import Draft202012Validator  # type: ignore
    except ImportError:
        print("note: `jsonschema` is not installed; skipping the JSON Schema check", file=sys.stderr)
        return None
    schema = json.loads((ROOT / "schemas" / "template-manifest.schema.json").read_text(encoding="utf-8"))
    validator = Draft202012Validator(schema)

    def check(manifest: dict) -> list[str]:
        with_files = dict(manifest, files=[])
        return [f"schema: {'/'.join(map(str, e.path)) or '(root)'}: {e.message}" for e in validator.iter_errors(with_files)]

    return check


# --------------------------------------------------------------------------------------------
# Packing.

def git_commit_for(folder: pathlib.Path) -> str | None:
    try:
        out = subprocess.run(["git", "log", "-1", "--format=%H", "--", str(folder)], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return None
    return out if re.fullmatch(r"[0-9a-f]{40}", out) else None


def manifest_bytes(manifest: dict) -> bytes:
    return (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode("utf-8")


def write_stored_zip(entries: list[tuple[str, bytes]]) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_STORED, allowZip64=False) as archive:
        for name, data in entries:
            info = zipfile.ZipInfo(name, date_time=ZIP_TIME)
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = 0o100644 << 16
            info.create_system = 3
            archive.writestr(info, data)
    return buffer.getvalue()


def pack(template: Template, manifest: dict, commit: str | None = None) -> bytes:
    if commit:
        manifest.setdefault("source", {})["commit"] = commit
    manifest["files"] = [
        {"path": path, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
        for path, data in sorted(template.files.items(), key=lambda kv: _package_order(kv[0]))
    ]
    entries = [(MANIFEST, manifest_bytes(manifest))]
    entries += [(path, template.files[path]) for path in sorted(template.files, key=_package_order)]
    data = write_stored_zip(entries)
    read_package(data)  # never publish what the reader would refuse
    return data


def _package_order(path: str) -> tuple[int, str]:
    rank = 0 if path.startswith("terraform/") else 1 if path.endswith(".json") else 2
    return rank, path


def read_package(data: bytes) -> dict:
    """Re-reads a package with the service's structural rules. Returns the manifest."""
    problems = []
    if len(data) > MAX_PACKAGE_BYTES:
        raise CheckError(["the package is larger than 16 MiB"])
    try:
        return _read_package(data, problems)
    except (zipfile.BadZipFile, ValueError, KeyError, EOFError) as error:
        raise CheckError(problems + [f"the package is damaged ({error})"]) from error


def _read_package(data: bytes, problems: list[str]) -> dict:
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        infos = archive.infolist()
        if len(infos) > MAX_ENTRIES:
            raise CheckError([f"more than {MAX_ENTRIES} entries"])
        names = set()
        contents: dict[str, bytes] = {}
        for info in infos:
            if not safe_entry_name(info.filename):
                problems.append(f"{info.filename!r}: unsafe name")
            if info.filename.lower() in names:
                problems.append(f"{info.filename}: duplicate entry")
            names.add(info.filename.lower())
            if info.compress_type != zipfile.ZIP_STORED or info.flag_bits & 0x41:
                problems.append(f"{info.filename}: must be stored, unencrypted")
            if (info.external_attr >> 16) & 0o170000 == 0o120000:
                problems.append(f"{info.filename}: symbolic link")
            if info.file_size > MAX_ENTRY_BYTES:
                problems.append(f"{info.filename}: larger than 2 MiB")
            body = archive.read(info)
            if binascii.crc32(body) & 0xFFFFFFFF != info.CRC:
                problems.append(f"{info.filename}: CRC mismatch")
            contents[info.filename] = body
    if MANIFEST not in contents:
        raise CheckError(problems + ["the package has no cloudforge-template.json"])
    manifest = json.loads(contents.pop(MANIFEST))
    listed = {f["path"]: f for f in manifest.get("files", [])}
    for path, body in contents.items():
        entry = listed.get(path)
        if entry is None:
            problems.append(f"{path}: not listed in the manifest")
        elif entry["bytes"] != len(body) or entry["sha256"] != hashlib.sha256(body).hexdigest():
            problems.append(f"{path}: does not match its manifest digest")
    problems += [f"{path}: listed but missing" for path in listed if path not in contents]
    if problems:
        raise CheckError(problems)
    return manifest


def package_file_name(manifest: dict) -> str:
    return f"{manifest['id']}-{manifest['version']}.cftemplate.zip"


# --------------------------------------------------------------------------------------------
# Index.

INDEX_SUMMARY_FIELDS = ("id", "name", "summary", "providers", "categories", "templateType", "difficulty", "lifecycle", "certifications", "tags", "license")


def index_entry(manifest: dict, package: bytes, url: str, published_at: str, featured: bool, order: int | None) -> dict:
    entry = {key: manifest.get(key) for key in INDEX_SUMMARY_FIELDS}
    entry["publisher"] = manifest.get("publisher", {}).get("name", "")
    entry["resourceCount"] = manifest["contents"]["resourceCount"]
    entry["featured"] = featured
    if order is not None:
        entry["order"] = order
    entry["versions"] = [{
        "version": manifest["version"],
        "packageUrl": url,
        "sha256": hashlib.sha256(package).hexdigest(),
        "bytes": len(package),
        "publishedAt": published_at,
        "compatibility": {"providers": manifest.get("compatibility", {}).get("providers", {})},
    }]
    return entry


def check_against_previous(index: dict, previous: dict | None) -> list[str]:
    """A version that was published once never changes: same id and version, same digest."""
    if not previous:
        return []
    old = {(t["id"], v["version"]): v["sha256"] for t in previous.get("templates", []) for v in t.get("versions", [])}
    problems = []
    for t in index["templates"]:
        for v in t["versions"]:
            before = old.get((t["id"], v["version"]))
            if before and before != v["sha256"]:
                problems.append(f"{t['id']} {v['version']}: the contents changed but the version did not; raise the version")
    return problems


def template_folders(paths: list[str] | None = None) -> list[pathlib.Path]:
    if paths:
        return [pathlib.Path(p).resolve() for p in paths]
    return sorted(p.parent for p in (ROOT / "templates").glob("*/*/" + MANIFEST))


def build(out: pathlib.Path, base_url: str, previous: dict | None, published_at: str | None = None) -> dict:
    catalogue = json.loads((ROOT / "catalogue.json").read_text(encoding="utf-8"))
    featured = catalogue.get("featured", [])
    order = {template_id: (i + 1) * 10 for i, template_id in enumerate(catalogue.get("order", []))}
    published_at = published_at or _dt.datetime.now(_dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    schema_check = jsonschema_checker()
    out.mkdir(parents=True, exist_ok=True)
    entries, problems, ids = [], [], set()
    for folder in template_folders():
        try:
            template = load_template(folder)
            manifest, _ = check_template(template, schema_check)
        except CheckError as error:
            problems += error.problems
            continue
        if manifest["id"] in ids:
            problems.append(f"{folder}: id `{manifest['id']}` is used twice")
            continue
        ids.add(manifest["id"])
        package = pack(template, manifest, git_commit_for(folder))
        name = package_file_name(manifest)
        (out / name).write_bytes(package)
        entries.append(index_entry(manifest, package, base_url.rstrip("/") + "/" + name, published_at, manifest["id"] in featured, order.get(manifest["id"])))
    index = {
        "format": "cloudforge.template-index",
        "schemaVersion": "1.0.0",
        "source": catalogue["source"],
        "generatedAt": published_at,
        "templates": sorted(entries, key=lambda e: (e.get("order", 1_000_000), e["id"])),
    }
    problems += check_against_previous(index, previous)
    if problems:
        raise CheckError(problems)
    (out / "index.json").write_bytes((json.dumps(index, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))
    return index


# --------------------------------------------------------------------------------------------
# Ed25519 (RFC 8032) and minisign signatures, so CI can check a signature exactly the way
# CloudForge will before it is published. Verification only needs public data.

_P = 2**255 - 19
_L = 2**252 + 27742317777372353535851937790883648493
_D = -121665 * pow(121666, _P - 2, _P) % _P
_SQRT_M1 = pow(2, (_P - 1) // 4, _P)


def _recover_x(y: int, sign: int) -> int | None:
    if y >= _P:
        return None
    x2 = (y * y - 1) * pow(_D * y * y + 1, _P - 2, _P)
    if x2 % _P == 0:
        return None if sign else 0
    x = pow(x2, (_P + 3) // 8, _P)
    if (x * x - x2) % _P:
        x = x * _SQRT_M1 % _P
    if (x * x - x2) % _P:
        return None
    if (x & 1) != sign:
        x = _P - x
    return x


_GY = 4 * pow(5, _P - 2, _P) % _P
_GX = _recover_x(_GY, 0)
_G = (_GX, _GY, 1, _GX * _GY % _P)


def _add(a, b):
    p1 = (a[1] - a[0]) * (b[1] - b[0]) % _P
    p2 = (a[1] + a[0]) * (b[1] + b[0]) % _P
    c = 2 * a[3] * b[3] * _D % _P
    d = 2 * a[2] * b[2] % _P
    e, f, g, h = p2 - p1, d - c, d + c, p2 + p1
    return (e * f % _P, g * h % _P, f * g % _P, e * h % _P)


def _mul(s: int, point):
    result = (0, 1, 1, 0)
    while s > 0:
        if s & 1:
            result = _add(result, point)
        point = _add(point, point)
        s >>= 1
    return result


def _equal(a, b) -> bool:
    return (a[0] * b[2] - b[0] * a[2]) % _P == 0 and (a[1] * b[2] - b[1] * a[2]) % _P == 0


def _decompress(data: bytes):
    if len(data) != 32:
        return None
    y = int.from_bytes(data, "little")
    sign = y >> 255
    y &= (1 << 255) - 1
    x = _recover_x(y, sign)
    return None if x is None else (x, y, 1, x * y % _P)


def _compress(point) -> bytes:
    zinv = pow(point[2], _P - 2, _P)
    x, y = point[0] * zinv % _P, point[1] * zinv % _P
    return int.to_bytes(y | ((x & 1) << 255), 32, "little")


def ed25519_verify(public: bytes, message: bytes, signature: bytes) -> bool:
    if len(public) != 32 or len(signature) != 64:
        return False
    a = _decompress(public)
    r = _decompress(signature[:32])
    if a is None or r is None:
        return False
    s = int.from_bytes(signature[32:], "little")
    if s >= _L:
        return False
    h = int.from_bytes(hashlib.sha512(signature[:32] + public + message).digest(), "little") % _L
    return _equal(_mul(s, _G), _add(r, _mul(h, a)))


def ed25519_public_and_sign(seed: bytes, message: bytes) -> tuple[bytes, bytes]:
    """For tests only: CI signs with minisign and never sees a secret key here."""
    h = hashlib.sha512(seed).digest()
    a = int.from_bytes(h[:32], "little")
    a &= (1 << 254) - 8
    a |= 1 << 254
    public = _compress(_mul(a, _G))
    r = int.from_bytes(hashlib.sha512(h[32:] + message).digest(), "little") % _L
    big_r = _compress(_mul(r, _G))
    k = int.from_bytes(hashlib.sha512(big_r + public + message).digest(), "little") % _L
    s = (r + k * a) % _L
    return public, big_r + int.to_bytes(s, 32, "little")


def parse_public_key(text: str) -> tuple[bytes, bytes]:
    """minisign public key (file or base64 line) -> (key id, Ed25519 key)."""
    line = next((l.strip() for l in text.splitlines() if l.strip() and not l.startswith("untrusted comment:")), "")
    raw = base64.b64decode(line, validate=True)
    if len(raw) != 42 or raw[:2] != b"Ed":
        raise CheckError(["the public key is not a minisign Ed25519 key"])
    return raw[2:10], raw[10:]


def verify_minisign(message: bytes, signature_text: str, public_key_text: str) -> str:
    """Checks a legacy (`Ed`) minisign signature and its trusted comment, as CloudForge does."""
    key_id, public = parse_public_key(public_key_text)
    lines = [l.rstrip("\r") for l in signature_text.splitlines()]
    while lines and not lines[-1]:
        lines.pop()
    if len(lines) != 4 or not lines[0].startswith("untrusted comment:") or not lines[2].startswith("trusted comment: "):
        raise CheckError(["the signature file is not in minisign format"])
    sig = base64.b64decode(lines[1], validate=True)
    if len(sig) != 74:
        raise CheckError(["the signature line has the wrong length"])
    if sig[:2] == b"ED":
        raise CheckError(["the signature is prehashed; CloudForge needs `minisign -S -l` (legacy) signatures"])
    if sig[:2] != b"Ed":
        raise CheckError(["unknown signature algorithm"])
    if sig[2:10] != key_id:
        raise CheckError(["the signature was made with a different key"])
    if not ed25519_verify(public, message, sig[10:]):
        raise CheckError(["the signature does not match the file"])
    trusted = lines[2][len("trusted comment: "):]
    global_sig = base64.b64decode(lines[3], validate=True)
    if not ed25519_verify(public, sig[10:] + trusted.encode("utf-8"), global_sig):
        raise CheckError(["the trusted comment does not match its signature"])
    return trusted


# --------------------------------------------------------------------------------------------

def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    check_cmd = sub.add_parser("check", help="check template folders (default: all)")
    check_cmd.add_argument("folders", nargs="*")
    build_cmd = sub.add_parser("build", help="pack every template and write index.json")
    build_cmd.add_argument("--out", required=True)
    build_cmd.add_argument("--base-url", required=True, help="where the packages will be downloaded from")
    build_cmd.add_argument("--previous", help="the last published index.json, to keep versions immutable")
    verify_cmd = sub.add_parser("verify-signature", help="check index.json.sig the way CloudForge does")
    verify_cmd.add_argument("file")
    verify_cmd.add_argument("signature")
    verify_cmd.add_argument("public_key", help="minisign .pub file or its base64 line")
    args = parser.parse_args(argv)

    try:
        if args.command == "check":
            schema_check = jsonschema_checker()
            problems = []
            folders = template_folders(args.folders)
            if not folders:
                problems.append("no templates found under templates/<provider>/<name>/")
            for folder in folders:
                try:
                    manifest, summary = check_template(load_template(folder), schema_check)
                    level = level_problem(manifest, summary)
                    if level:
                        raise CheckError([f"{folder.relative_to(ROOT).as_posix()}: {level}"])
                    print(f"ok   {manifest['id']} {manifest['version']} {manifest['difficulty']} ({summary.managed} resources)")
                except CheckError as error:
                    problems += error.problems
            if problems:
                raise CheckError(problems)
        elif args.command == "build":
            previous = None
            if args.previous and pathlib.Path(args.previous).is_file() and pathlib.Path(args.previous).stat().st_size:
                previous = json.loads(pathlib.Path(args.previous).read_text(encoding="utf-8"))
            index = build(pathlib.Path(args.out), args.base_url, previous)
            print(f"built {len(index['templates'])} templates into {args.out}")
        elif args.command == "verify-signature":
            key_arg = pathlib.Path(args.public_key)
            key_text = key_arg.read_text(encoding="utf-8") if key_arg.is_file() else args.public_key
            trusted = verify_minisign(pathlib.Path(args.file).read_bytes(), pathlib.Path(args.signature).read_text(encoding="utf-8"), key_text)
            print(f"signature ok (trusted comment: {trusted})")
    except CheckError as error:
        for problem in error.problems:
            print(f"error: {problem}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
