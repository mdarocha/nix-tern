#!/usr/bin/env python3
"""Pin the latest stable Tern release in source.json, if it is newer, or the version given.

The commit to build comes from the release's signed manifest, so neither the
build service nor a moved tag can choose the source.
"""

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
import urllib.error
import urllib.request
from pathlib import Path
from typing import NoReturn

BUILD_URL = "https://build.stencil.so"
RELEASES_URL = "https://github.com/stencil-hq/tern/releases/tag"
REPOSITORY = "stencil-hq/tern"
TARGET = "linux-x86_64"
CHANNEL = "stable"
# Prefixed to the manifest before signing; not part of the published file.
SIGNATURE_CONTEXT = b"stencil.build-manifest.v1\n"
# Cloudflare in front of Stencil rejects Python-urllib's User-Agent (error 1010).
USER_AGENT = "update-tern"
TIMEOUT_SECONDS = 60

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = Path("package")
SOURCE = PACKAGE / "source.json"
LOCK = Path("flake.lock")
KEY_PATH = ROOT / PACKAGE / "release-key.pem"

RUST_OVERLAY = "rust-overlay"
# Nix rejects it and reports the hash it got.
FAKE_HASH = f"sha256-{'A' * 43}="


def fail(message: str) -> NoReturn:
    sys.exit(f"update-tern: {message}")


def get(path: str) -> bytes:
    request = urllib.request.Request(
        BUILD_URL + path, headers={"User-Agent": USER_AGENT}
    )
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
            return response.read()
    except urllib.error.URLError as error:
        fail(f"{request.full_url}: {error}")


def parse_version(version: str) -> tuple[int, ...]:
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        fail(f"unexpected version {version!r}")
    return tuple(int(part) for part in version.split("."))


def latest_version() -> str:
    return json.loads(get(f"/api/products/tern/latest/{TARGET}?channel={CHANNEL}"))[
        "build"
    ]["version"]


def signed_manifest(version: str) -> list[list[str]]:
    """Returns the manifest's lines, split into fields, once its signature verifies."""
    path = f"/web/tern/{version}/tern-build-manifest.txt"
    manifest = get(path)

    with tempfile.NamedTemporaryFile() as signature:
        signature.write(get(f"{path}.sig"))
        signature.flush()
        verified = subprocess.run(
            [
                "openssl",
                "dgst",
                "-sha256",
                "-verify",
                KEY_PATH,
                "-signature",
                signature.name,
            ],
            input=SIGNATURE_CONTEXT + manifest,
            stdout=subprocess.DEVNULL,
            check=False,
        )
    if verified.returncode != 0:
        fail(f"the manifest of Tern {version} is not signed with {KEY_PATH.name}")

    return [line.split(" ") for line in manifest.decode().splitlines()]


def signed_commit(version: str) -> str:
    manifest = signed_manifest(version)

    for expected in (["product", "tern"], ["version", version], ["channel", CHANNEL]):
        if [line for line in manifest if line[0] == expected[0]] != [expected]:
            fail(f"the manifest does not have the {expected[0]} {expected[1]}")

    sources = [" ".join(line[1:]) for line in manifest if line[0] == "source"]
    commit = re.fullmatch(
        rf"{re.escape(REPOSITORY)}@([0-9a-f]{{40}})", "\n".join(sources)
    )
    if commit is None:
        fail(f"the manifest does not name one commit of {REPOSITORY}, but {sources}")
    return commit[1]


def nix(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["nix", "--extra-experimental-features", "nix-command flakes", *args],
        capture_output=True,
        text=True,
        check=False,
    )


def nix_output(*args: str) -> str:
    result = nix(*args)
    if result.returncode != 0:
        fail(f"nix {args[0]} failed:\n{result.stderr}")
    return result.stdout.strip()


class Candidate:
    """A copy of the flake with another source.json, so a failed update changes nothing."""

    def __init__(self, root: Path, version: str, rev: str) -> None:
        shutil.copytree(
            ROOT,
            root,
            symlinks=True,
            ignore=shutil.ignore_patterns(".git", ".direnv", "result"),
        )
        self.root = root
        self.flake = f"path:{root}"
        self.source = {
            "version": version,
            "rev": rev,
            "hash": FAKE_HASH,
            "cargoHash": FAKE_HASH,
            "rustToolchain": "",
        }

    def pin(self, key: str, value: str) -> None:
        self.source[key] = value
        (self.root / SOURCE).write_text(json.dumps(self.source, indent=2) + "\n")

    def pin_hash(self, key: str, attribute: str) -> None:
        self.pin(key, FAKE_HASH)
        errors = nix("build", "--no-link", f"{self.flake}#{attribute}").stderr
        got = re.search(r"^\s*got:\s+(sha256-\S+)$", errors, re.MULTILINE)
        if got is None:
            fail(f"Nix did not report the hash of {attribute}:\n{errors}")
        self.pin(key, got[1])

    def update_rust_overlay(self) -> bool:
        """Updates rust-overlay if the locked one lacks the toolchain. Returns whether it did."""
        toolchain = f"{self.flake}#tern.cargoDeps.drvPath"
        if nix("eval", toolchain).returncode == 0:
            return False

        nix_output("flake", "update", RUST_OVERLAY, "--flake", self.flake)
        nix_output("eval", toolchain)
        return True

    def failing_patches(self, tern: Path) -> dict[str, str]:
        """Returns what patch prints for each patch that does not apply to Tern's source."""
        # The build's own patch, because git apply is stricter about context.
        gnupatch = nix_output(
            "build",
            "--no-link",
            "--print-out-paths",
            "--inputs-from",
            self.flake,
            "nixpkgs#gnupatch",
        )

        failures = {}
        for patch in sorted((ROOT / PACKAGE / "patches").glob("*.patch")):
            result = subprocess.run(
                [
                    f"{gnupatch}/bin/patch",
                    "--strip=1",
                    "--dry-run",
                    "--force",
                    f"--directory={tern}",
                    f"--input={patch}",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                check=False,
            )
            if result.returncode != 0:
                failures[patch.name] = result.stdout.strip()
        return failures


def replace(path: Path, content: bytes) -> None:
    new = path.with_name(f"{path.name}.new")
    new.write_bytes(content)
    new.replace(path)


def summary(
    source: dict[str, str], overlay_updated: bool, failures: dict[str, str]
) -> str:
    parts = [f"[Release notes]({RELEASES_URL}/v{source['version']})"]

    if failures:
        parts.append(
            "> [!WARNING]\n"
            "> The build will fail: these patches don't apply to this release. "
            "Fix them on this branch."
        )
        parts += [
            f"`{name}`:\n\n```\n{output}\n```" for name, output in failures.items()
        ]

    if overlay_updated:
        parts.append(f"Updates {RUST_OVERLAY} too, for {source['rustToolchain']}.")

    return "\n\n".join(parts) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "version",
        nargs="?",
        help="pin this version, even if it is not newer than the current one",
    )
    parser.add_argument(
        "--summary",
        type=Path,
        metavar="FILE",
        help="write a pull request description to FILE",
    )
    args = parser.parse_args()

    version = args.version or latest_version()
    release = parse_version(version)

    source_path = ROOT / SOURCE
    current = json.loads(source_path.read_text())["version"]
    if args.version is None and release <= parse_version(current):
        print(f"Tern {current} is up to date (latest is {version})")
        return

    rev = signed_commit(version)

    with tempfile.TemporaryDirectory(prefix="update-tern-") as directory:
        candidate = Candidate(Path(directory) / "flake", version, rev)

        print(f"Fetching {REPOSITORY}@{rev}", flush=True)
        candidate.pin_hash("hash", "tern.src")
        tern = Path(
            nix_output(
                "build", "--no-link", "--print-out-paths", f"{candidate.flake}#tern.src"
            )
        )

        toolchain = tomllib.loads((tern / "rust-toolchain.toml").read_text())[
            "toolchain"
        ]
        candidate.pin("rustToolchain", toolchain["channel"])
        overlay_updated = candidate.update_rust_overlay()

        failures = candidate.failing_patches(tern)

        print("Fetching the crates", flush=True)
        candidate.pin_hash("cargoHash", "tern.cargoDeps")

        # The lock first: with the old source.json, a newer rust-overlay still builds.
        if overlay_updated:
            replace(ROOT / LOCK, (candidate.root / LOCK).read_bytes())
        replace(source_path, (candidate.root / SOURCE).read_bytes())

    print(f"Pinned Tern {version}")
    for name, output in failures.items():
        print(f"\n{name} does not apply:\n{output}")

    if args.summary is not None:
        args.summary.write_text(summary(candidate.source, overlay_updated, failures))


if __name__ == "__main__":
    main()
