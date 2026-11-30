"""Tests for tools/cftemplate.py. Run: python -m unittest discover -s tools"""
import base64
import copy
import hashlib
import io
import json
import pathlib
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import cftemplate as c  # noqa: E402

VERSIONS = 'terraform {\n  required_providers {\n    azurerm = {\n      source  = "hashicorp/azurerm"\n      version = ">= 4.0.0, < 6.0.0"\n    }\n  }\n}\n'
MAIN = 'resource "azurerm_resource_group" "main" {\n  name     = "${var.prefix}-rg"\n  location = var.location\n}\n'
VARIABLES = 'variable "prefix" {\n  type = string\n}\n\nvariable "location" {\n  type = string\n}\n'
MANIFEST = {
    "format": "cloudforge.template", "schemaVersion": "1.0.0", "id": "example.azure.rg", "name": "Resource group",
    "version": "1.0.0", "summary": "One resource group.", "templateType": "component", "providers": ["azure"],
    "categories": ["governance"], "difficulty": "beginner", "lifecycle": "stable", "publisher": {"name": "Test"},
    "license": "MIT", "compatibility": {"providers": {"registry.terraform.io/hashicorp/azurerm": ">= 4.0.0, < 6.0.0"}},
    "contents": {}, "assets": {"readme": "README.md", "license": "LICENSE"},
}


def template(manifest=None, **files):
    base = {
        "terraform/versions.tf": VERSIONS.encode(), "terraform/main.tf": MAIN.encode(),
        "terraform/variables.tf": VARIABLES.encode(), "README.md": b"# RG\n", "LICENSE": b"MIT\n",
    }
    for name, text in files.items():
        key = name.replace("__", "/").replace("_tf", ".tf").replace("_json", ".json")
        if text is None:
            base.pop(key, None)
        else:
            base[key] = text.encode()
    return c.Template(pathlib.Path("/tmp/example"), copy.deepcopy(manifest or MANIFEST), base)


def problems_of(t):
    try:
        c.check_template(t)
    except c.CheckError as error:
        return "\n".join(error.problems)
    return ""


class Ed25519(unittest.TestCase):
    def test_rfc8032_vector_1(self):
        seed = bytes.fromhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
        public, signature = c.ed25519_public_and_sign(seed, b"")
        self.assertEqual(public.hex(), "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
        self.assertEqual(signature.hex()[:32], "e5564300c360ac729086e2cc806e828a")
        self.assertTrue(c.ed25519_verify(public, b"", signature))
        self.assertFalse(c.ed25519_verify(public, b"x", signature))

    def test_minisign_round_trip_and_tampering(self):
        seed, key_id, message = b"\x07" * 32, bytes(range(1, 9)), b'{"format":"cloudforge.template-index"}\n'
        public, sig = c.ed25519_public_and_sign(seed, message)
        trusted = "cloudforge-templates catalogue-v0.1.0"
        _, global_sig = c.ed25519_public_and_sign(seed, sig + trusted.encode())
        pub_text = "untrusted comment: minisign public key\n" + base64.b64encode(b"Ed" + key_id + public).decode() + "\n"
        sig_text = "untrusted comment: sig\n" + base64.b64encode(b"Ed" + key_id + sig).decode() + f"\ntrusted comment: {trusted}\n" + base64.b64encode(global_sig).decode() + "\n"
        self.assertEqual(c.verify_minisign(message, sig_text, pub_text), trusted)
        with self.assertRaises(c.CheckError):
            c.verify_minisign(message + b" ", sig_text, pub_text)
        with self.assertRaises(c.CheckError):
            c.verify_minisign(message, sig_text.replace(trusted, trusted + "x"), pub_text)
        prehashed = "untrusted comment: sig\n" + base64.b64encode(b"ED" + key_id + sig).decode() + f"\ntrusted comment: {trusted}\n" + base64.b64encode(global_sig).decode() + "\n"
        with self.assertRaisesRegex(c.CheckError, "legacy"):
            c.verify_minisign(message, prehashed, pub_text)


class Hcl(unittest.TestCase):
    def test_comments_are_masked_but_strings_and_heredocs_kept(self):
        text = 'a = "x # not a comment" # comment\n/* resource "x" "y" {} */\nb = <<EOT\n# kept\nEOT\n'
        masked = c.mask_comments(text)
        self.assertIn('"x # not a comment"', masked)
        self.assertNotIn("# comment", masked)
        self.assertNotIn('resource "x"', masked)
        self.assertIn("# kept", masked)
        self.assertEqual(masked.count("\n"), text.count("\n"))

    def test_summary_counts_blocks_and_reads_required_providers(self):
        s = c.summarize({"versions.tf": VERSIONS, "main.tf": MAIN + '\ndata "azurerm_client_config" "current" {}\n', "variables.tf": VARIABLES})
        self.assertEqual(s.managed, 1)
        self.assertEqual(s.addresses, {"azurerm_resource_group.main", "data.azurerm_client_config.current"})
        self.assertEqual(s.variables, {"prefix", "location"})
        self.assertEqual(s.providers, {"registry.terraform.io/hashicorp/azurerm": ">= 4.0.0, < 6.0.0"})
        self.assertEqual(s.findings, [])

    def test_high_risk_constructs_are_found(self):
        cases = {
            'resource "null_resource" "x" {\n  provisioner "local-exec" {\n    command = "echo"\n  }\n}\n': "PROVISIONER",
            'data "external" "x" {\n  program = ["sh"]\n}\n': "EXTERNAL_DATA",
            'data "http" "x" {\n  url = "https://example.com"\n}\n': "HTTP_DATA",
            'module "m" {\n  source = "./child"\n}\n': "MODULE_LOCAL_UNSUPPORTED",
            'module "m" {\n  source  = "Azure/naming/azurerm"\n  version = "~> 0.4"\n}\n': "MODULE_UNPINNED",
            'module "m" {\n  source = "git::https://example.com/m.git?ref=main"\n}\n': "MODULE_UNPINNED",
            'locals {\n  x = file("../secret.txt")\n}\n': "FILE_OUTSIDE_ROOT",
            'resource "x" "y" {\n  admin_password = "hunter2"\n}\n': "SENSITIVE_LITERAL",
        }
        for text, code in cases.items():
            with self.subTest(code=code):
                self.assertTrue(any(code in f for f in c.summarize({"main.tf": text}).findings), c.summarize({"main.tf": text}).findings)
        pinned = 'module "m" {\n  source  = "Azure/naming/azurerm"\n  version = "0.4.2"\n}\n'
        self.assertEqual(c.summarize({"main.tf": pinned}).findings, [])
        self.assertEqual(c.summarize({"main.tf": 'resource "x" "y" {\n  admin_password = var.password\n}\n'}).findings, [])
        imds = 'resource "aws_instance" "x" {\n  metadata_options {\n    http_tokens = "required"\n  }\n}\n'
        self.assertEqual(c.summarize({"main.tf": imds}).findings, [], "the IMDS token policy is not a secret")


class Levels(unittest.TestCase):
    def summary(self, text):
        return c.summarize({"main.tf": text})

    def test_basic_must_stay_small(self):
        one = 'resource "aws_vpc" "a" {}\nresource "aws_subnet" "b" {}\n'
        self.assertIsNone(c.level_problem({"difficulty": "beginner", "scope": "resource"}, self.summary(one)))
        two_networks = one + 'resource "aws_vpc" "c" {}\n'
        self.assertIn("Basic", c.level_problem({"difficulty": "beginner"}, self.summary(two_networks)))

    def test_advanced_needs_logging_and_connectivity_or_governance(self):
        many = "".join(f'resource "aws_s3_bucket" "b{i}" {{}}\n' for i in range(40))
        self.assertIn("Advanced", c.level_problem({"difficulty": "advanced", "scope": "platform"}, self.summary(many)))
        governed = many + 'resource "aws_cloudtrail" "t" {}\nresource "aws_organizations_policy" "p" {}\n'
        self.assertIsNone(c.level_problem({"difficulty": "advanced", "scope": "organisation"}, self.summary(governed)))


class Checks(unittest.TestCase):
    def test_clean_template_passes_and_contents_are_computed(self):
        manifest, summary = c.check_template(template())
        self.assertEqual(manifest["contents"]["resourceCount"], 1)
        self.assertEqual(manifest["contents"]["terraformFiles"], ["main.tf", "variables.tf", "versions.tf"])
        self.assertEqual(summary.managed, 1)

    def test_manifest_must_match_versions_tf(self):
        m = copy.deepcopy(MANIFEST)
        m["compatibility"]["providers"]["registry.terraform.io/hashicorp/azurerm"] = "~> 4.0"
        self.assertIn("versions.tf says", problems_of(template(m)))
        m["compatibility"]["providers"] = {}
        self.assertIn("missing", problems_of(template(m)))
        m["compatibility"]["providers"] = {"registry.terraform.io/hashicorp/azurerm": ">=4.0.0,<6.0.0", "registry.terraform.io/hashicorp/random": "3.6.0"}
        self.assertIn("does not use this provider", problems_of(template(m)))

    def test_layout_parameters_and_authored_contents_are_checked(self):
        bad_layout = template(layout_json='{"resources": {"azurerm_virtual_network.nope": {}}}')
        self.assertIn("not declared in the Terraform", problems_of(bad_layout))
        bad_params = template(**{"parameters.schema_json": '{"properties": {"region": {}}}'})
        self.assertIn("not a Terraform variable", problems_of(bad_params))
        m = copy.deepcopy(MANIFEST)
        m["contents"] = {"resourceCount": 7}
        self.assertIn("contents.resourceCount", problems_of(template(m)))
        m = copy.deepcopy(MANIFEST)
        m["files"] = []
        self.assertIn("leave this out", problems_of(template(m)))

    def test_manifest_field_rules(self):
        for field, value, expect in [("id", "Example", "id:"), ("version", "1.0", "version:"), ("difficulty", "expert", "difficulty"), ("providers", ["oracle"], "providers"), ("tags", ["Not Kebab"], "tags")]:
            m = copy.deepcopy(MANIFEST)
            m[field] = value
            with self.subTest(field=field):
                self.assertIn(expect, problems_of(template(m)))
        self.assertIn("LICENSE", problems_of(template(LICENSE=None)))


class Packages(unittest.TestCase):
    def test_pack_is_reproducible_and_readable(self):
        t = template()
        manifest, _ = c.check_template(t)
        first = c.pack(t, copy.deepcopy(manifest))
        second = c.pack(t, copy.deepcopy(manifest))
        self.assertEqual(first, second)
        read = c.read_package(first)
        self.assertEqual([f["path"] for f in read["files"]][:3], ["terraform/main.tf", "terraform/variables.tf", "terraform/versions.tf"])
        with zipfile.ZipFile(io.BytesIO(first)) as archive:
            self.assertTrue(all(i.compress_type == zipfile.ZIP_STORED for i in archive.infolist()))
            self.assertEqual(archive.namelist()[0], c.MANIFEST)

    def test_reader_refuses_changed_bytes(self):
        t = template()
        manifest, _ = c.check_template(t)
        data = bytearray(c.pack(t, manifest))
        at = bytes(data).find(b"azurerm_resource_group")
        data[at] ^= 0x20
        with self.assertRaises(c.CheckError):
            c.read_package(bytes(data))

    def test_published_versions_never_change(self):
        index = {"templates": [{"id": "example.azure.rg", "versions": [{"version": "1.0.0", "sha256": "a" * 64}]}]}
        previous = {"templates": [{"id": "example.azure.rg", "versions": [{"version": "1.0.0", "sha256": "b" * 64}]}]}
        self.assertTrue(c.check_against_previous(index, previous))
        self.assertEqual(c.check_against_previous(index, None), [])
        previous["templates"][0]["versions"][0]["sha256"] = "a" * 64
        self.assertEqual(c.check_against_previous(index, previous), [])

    def test_repository_templates_build(self):
        with tempfile.TemporaryDirectory() as out:
            index = c.build(pathlib.Path(out), "https://github.com/fXrazor/cloudforge-templates/releases/download/test", None, "2026-11-26T00:00:00Z")
            self.assertGreaterEqual(len(index["templates"]), 1)
            for entry in index["templates"]:
                version = entry["versions"][0]
                data = (pathlib.Path(out) / version["packageUrl"].rsplit("/", 1)[1]).read_bytes()
                self.assertEqual(hashlib.sha256(data).hexdigest(), version["sha256"])
                self.assertTrue(version["packageUrl"].startswith("https://"))
            json.loads((pathlib.Path(out) / "index.json").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
