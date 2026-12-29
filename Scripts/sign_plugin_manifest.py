#!/usr/bin/env python3
"""
sign_plugin_manifest.py - DeepBase Plugin Manifest RSA-2048 / RFC 8785 JCS Signer

Generates and self-verifies `plugins.manifest.json` compatible with:
  - Core/DeepBase.Manifest.Verifier.pas (TManifestVerifier)
  - Core/DeepBase.Plugins.Verifier.pas (TSignedManifestDllTrustVerifier)
  - Core/DeepBase.Crypto.JCS.pas (RFC 8785 JCS)

Security guarantees:
  - Rejects duplicate JSON keys on both input and output via strict object_pairs_hook.
  - Supports both external C-ABI `.dll` and zero-code `.plugin.json` artifacts.
  - Enforces explicit `--generation` or monotonic `--state-file` (no guessing).
  - Never stores private keys in the repository; supports `--keygen` to create a
    2048-bit RSA key pair at a caller-specified secret path.
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import json
import math
import os
import re
import struct
import sys
from pathlib import Path
from typing import Any

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa

MAX_SAFE_INT = (1 << 53) - 1
CHANNEL_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,47}$")
PLUGIN_MAX_VALID_DAYS = 400
PLUGIN_CABI_VERSION = "1.2"
_PE_MACHINE_AMD64 = 0x8664
_PE_CHAR_DLL = 0x2000
_BANNED_IMPORT_RE = re.compile(r"^(vcl.*\.bpl|fmx.*\.bpl|sk4d\.dll)$", re.IGNORECASE)


def _validate_channel(channel: str) -> str:
    clean = str(channel or "").strip()
    if not CHANNEL_RE.match(clean):
        raise ValueError(
            f"Invalid channel {channel!r}: must match ^[a-z0-9][a-z0-9-]{{0,47}}$"
        )
    return clean


def _read_cstr(data: bytes, offset: int) -> str:
    if offset < 0 or offset >= len(data):
        return ""
    end = data.find(b"\x00", offset)
    if end < 0:
        end = len(data)
    return data[offset:end].decode("ascii", errors="ignore")


def _rva_to_offset(rva: int, sections: list[tuple[int, int, int, int]]) -> int | None:
    for vaddr, vsize, raw_ptr, raw_size in sections:
        span = max(vsize, raw_size)
        if vaddr <= rva < vaddr + span:
            off = raw_ptr + (rva - vaddr)
            return off if 0 <= off else None
    return None


def validate_pe_dll_no_ui_bloat(path: Path) -> None:
    data = path.read_bytes()
    if len(data) < 0x100 or data[:2] != b"MZ":
        raise ValueError(f"{path.name}: missing MZ DOS header")
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if e_lfanew + 24 > len(data) or data[e_lfanew : e_lfanew + 4] != b"PE\x00\x00":
        raise ValueError(f"{path.name}: missing PE signature")
    machine = struct.unpack_from("<H", data, e_lfanew + 4)[0]
    num_sections = struct.unpack_from("<H", data, e_lfanew + 6)[0]
    opt_size = struct.unpack_from("<H", data, e_lfanew + 20)[0]
    chars = struct.unpack_from("<H", data, e_lfanew + 22)[0]
    if machine != _PE_MACHINE_AMD64:
        raise ValueError(f"{path.name}: expected x64 (0x8664), got 0x{machine:04x}")
    if (chars & _PE_CHAR_DLL) == 0:
        raise ValueError(f"{path.name}: missing IMAGE_FILE_DLL flag")

    opt_off = e_lfanew + 24
    if opt_off + opt_size > len(data) or opt_size < 0x78:
        return
    magic = struct.unpack_from("<H", data, opt_off)[0]
    if magic != 0x20B:  # PE32+
        raise ValueError(f"{path.name}: expected PE32+ optional header")
    dd_off = opt_off + 112
    if dd_off + 16 > len(data):
        return
    imp_rva, imp_size = struct.unpack_from("<II", data, dd_off + 8)
    if imp_rva == 0 or imp_size == 0:
        return

    sec_off = opt_off + opt_size
    sections: list[tuple[int, int, int, int]] = []
    for i in range(num_sections):
        so = sec_off + i * 40
        if so + 40 > len(data):
            break
        vsize, vaddr, raw_size, raw_ptr = struct.unpack_from("<IIII", data, so + 8)
        sections.append((vaddr, vsize, raw_ptr, raw_size))

    imp_off = _rva_to_offset(imp_rva, sections)
    if imp_off is None:
        return
    pos = imp_off
    while pos + 20 <= len(data):
        orig_thunk, _ts, _fwd, name_rva, first_thunk = struct.unpack_from("<IIIII", data, pos)
        if orig_thunk == 0 and name_rva == 0 and first_thunk == 0:
            break
        name_off = _rva_to_offset(name_rva, sections)
        if name_off is not None:
            dll_name = _read_cstr(data, name_off).strip()
            if _BANNED_IMPORT_RE.match(dll_name):
                raise ValueError(f"{path.name}: forbidden UI/Skia bloat import {dll_name!r}")
        pos += 20


def _strict_pairs_hook(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    obj: dict[str, Any] = {}
    for k, v in pairs:
        if k in obj:
            raise ValueError(f"Duplicate JSON key rejected: {k!r}")
        obj[k] = v
    return obj


def load_json_strict(raw_bytes: bytes) -> Any:
    if raw_bytes.startswith(b"\xef\xbb\xbf"):
        raw_bytes = raw_bytes[3:]
    text = raw_bytes.decode("utf-8")
    return json.loads(text, object_pairs_hook=_strict_pairs_hook)


def jcs_canonicalize(value: Any) -> str:
    """RFC 8785 JCS canonicalization matching DeepBase.Crypto.JCS.pas."""
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        if abs(value) > MAX_SAFE_INT:
            raise ValueError(f"Integer exceeds safe JCS range (2^53-1): {value}")
        return str(value)
    if isinstance(value, float):
        if not math.isfinite(value):
            raise ValueError("Non-finite float not allowed in JCS")
        if value == 0.0:
            return "0"
        return json.dumps(value, allow_nan=False)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, list):
        return "[" + ",".join(jcs_canonicalize(item) for item in value) + "]"
    if isinstance(value, dict):
        # RFC 8785 sorts object keys by UTF-16 code units
        keys = sorted(value.keys(), key=lambda s: s.encode("utf-16-be"))
        parts = [
            f"{json.dumps(k, ensure_ascii=False)}:{jcs_canonicalize(value[k])}"
            for k in keys
        ]
        return "{" + ",".join(parts) + "}"
    raise TypeError(f"Unsupported type for JCS: {type(value).__name__}")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest().lower()


def cmd_keygen(priv_out: Path, pub_out: Path) -> None:
    priv_out.parent.mkdir(parents=True, exist_ok=True)
    pub_out.parent.mkdir(parents=True, exist_ok=True)
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    priv_pem = key.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.TraditionalOpenSSL,
        encryption_algorithm=serialization.NoEncryption(),
    )
    # DeepBase.Crypto.RSA strictly requires SPKI ("-----BEGIN PUBLIC KEY-----") for public keys
    # and PKCS#1 ("-----BEGIN RSA PRIVATE KEY-----") for private keys.
    pub_pem = key.public_key().public_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PublicFormat.SubjectPublicKeyInfo,
    )
    priv_out.write_bytes(priv_pem)
    pub_out.write_bytes(pub_pem)
    print(f"KEYGEN_OK private={priv_out} public={pub_out}")


def resolve_generation(explicit_gen: int | None, state_file: Path | None) -> int:
    if explicit_gen is not None:
        if explicit_gen < 1 or explicit_gen > MAX_SAFE_INT:
            raise ValueError("generation must be between 1 and 2^53-1")
        return explicit_gen
    if state_file is None:
        raise ValueError("Must specify either --generation <N> or --state-file <path>")
    cur = 0
    if state_file.exists():
        data = load_json_strict(state_file.read_bytes())
        cur = int(data.get("last_generation", 0))
    nxt = cur + 1
    state_file.parent.mkdir(parents=True, exist_ok=True)
    state_file.write_text(
        json.dumps({"last_generation": nxt}, indent=2) + "\n", encoding="utf-8"
    )
    return nxt


def sign_manifest(
    plugins_dir: Path,
    key_file: Path,
    key_id: str,
    artifact_id: str,
    generation: int,
    valid_days: int,
    output_path: Path | None,
    key_usage: str = "plugin_official_bundle",
    app_id: str = "",
    channel: str = "stable-v1",
    min_host_version: str = "",
    max_host_version: str = "",
    allow_empty: bool = False,
) -> Path:
    channel = _validate_channel(channel)
    if valid_days < 1 or valid_days > PLUGIN_MAX_VALID_DAYS:
        raise ValueError(f"valid_days must be between 1 and {PLUGIN_MAX_VALID_DAYS}")
    if not plugins_dir.is_dir():
        raise FileNotFoundError(f"Plugins dir not found: {plugins_dir}")
    if not key_file.is_file():
        raise FileNotFoundError(f"Private key file not found: {key_file}")

    private_key = serialization.load_pem_private_key(key_file.read_bytes(), password=None)
    if not isinstance(private_key, rsa.RSAPrivateKey):
        raise ValueError("Key file must contain an RSA private key")

    entries: dict[str, dict[str, Any]] = {}
    seen_lower: set[str] = set()

    candidates = sorted(
        list(plugins_dir.glob("*.dll")) + list(plugins_dir.glob("*.plugin.json")),
        key=lambda p: p.name.lower(),
    )
    if not candidates and not allow_empty:
        raise ValueError("No *.dll or *.plugin.json artifacts found (use --allow-empty for emergency clear bundles)")
    for p in candidates:
        if not p.is_file():
            continue
        name = p.name
        low = name.lower()
        if low in seen_lower:
            raise ValueError(f"Duplicate normalized plugin filename: {name}")
        seen_lower.add(low)

        digest = sha256_file(p)
        if low.endswith(".dll"):
            if channel.startswith("pack-"):
                raise ValueError(f"Pack-only channel {channel!r} forbids native DLL: {name}")
            validate_pe_dll_no_ui_bloat(p)
            entries[name] = {"dll": name, "sha256": digest, "abi": PLUGIN_CABI_VERSION}
        else:
            # Validate .plugin.json strictly before signing
            parsed = load_json_strict(p.read_bytes())
            if not isinstance(parsed, dict) or parsed.get("schema_version") != 1:
                raise ValueError(f"Invalid .plugin.json schema_version in {name}")
            entries[name] = {"file": name, "sha256": digest}

    now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
    issued = now - dt.timedelta(seconds=60)
    expires = now + dt.timedelta(days=valid_days)

    manifest: dict[str, Any] = {
        "artifact_id": artifact_id,
        "artifact_type": "plugin_bundle",
        "version": f"1.0.{generation}",
        "schema_version": 1,
        "algorithm": "rsa-sha256",
        "abi": PLUGIN_CABI_VERSION,
        "signing_key_id": key_id,
        "key_usage": key_usage,
        "channel": channel,
        "generation": generation,
        "issued_at": issued.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "expires_at": expires.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "plugins": entries,
    }
    if app_id:
        manifest["app_id"] = app_id
    if min_host_version:
        manifest["min_host_version"] = min_host_version
    if max_host_version:
        manifest["max_host_version"] = max_host_version

    canonical_bytes = jcs_canonicalize(manifest).encode("utf-8")
    sig_bytes = private_key.sign(canonical_bytes, padding.PKCS1v15(), hashes.SHA256())
    manifest["signature"] = base64.b64encode(sig_bytes).decode("ascii")

    out_file = output_path or (plugins_dir / "plugins.manifest.json")
    out_text = json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    out_file.write_text(out_text, encoding="utf-8")

    # Immediate cryptographic self-verification (strict duplicate-key re-parse + JCS + RSA verify)
    reparsed = load_json_strict(out_file.read_bytes())
    sig_b64 = reparsed.pop("signature")
    verify_bytes = jcs_canonicalize(reparsed).encode("utf-8")
    private_key.public_key().verify(
        base64.b64decode(sig_b64), verify_bytes, padding.PKCS1v15(), hashes.SHA256()
    )
    print(
        f"SIGN_AND_VERIFY_OK manifest={out_file} generation={generation} "
        f"key_id={key_id} artifacts={len(entries)}"
    )
    for k, v in entries.items():
        print(f"  - {k}: sha256={v['sha256'][:16]}...")
    return out_file


def main() -> int:
    ap = argparse.ArgumentParser(description="DeepBase RSA-SHA256 Plugin Manifest Signer")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_kg = sub.add_parser("keygen", help="Generate RSA-2048 private/public PEM key pair")
    p_kg.add_argument("--private-out", required=True)
    p_kg.add_argument("--public-out", required=True)

    p_sign = sub.add_parser("sign", help="Sign all *.dll and *.plugin.json in a Plugins dir")
    p_sign.add_argument("--plugins-dir", required=True)
    p_sign.add_argument("--key-file", default=os.environ.get("DEEPBASE_PLUGIN_SIGN_KEY", ""))
    p_sign.add_argument("--key-id", default="local-dev-2026")
    p_sign.add_argument("--key-usage", default="plugin_official_bundle")
    p_sign.add_argument("--app-id", default="")
    p_sign.add_argument("--channel", default="stable-v1")
    p_sign.add_argument("--min-host-version", default="")
    p_sign.add_argument("--max-host-version", default="")
    p_sign.add_argument("--allow-empty", action="store_true")
    p_sign.add_argument("--artifact-id", default="deepbase.plugins")
    p_sign.add_argument("--generation", type=int, default=None)
    p_sign.add_argument("--state-file", default=None)
    p_sign.add_argument("--valid-days", type=int, default=365)
    p_sign.add_argument("--output", default=None)

    args = ap.parse_args()
    if args.cmd == "keygen":
        cmd_keygen(Path(args.private_out), Path(args.public_out))
        return 0

    if not args.key_file:
        print("ERROR: --key-file or DEEPBASE_PLUGIN_SIGN_KEY is required", file=sys.stderr)
        return 2

    gen = resolve_generation(args.generation, Path(args.state_file) if args.state_file else None)
    sign_manifest(
        plugins_dir=Path(args.plugins_dir),
        key_file=Path(args.key_file),
        key_id=args.key_id,
        artifact_id=args.artifact_id,
        generation=gen,
        valid_days=args.valid_days,
        output_path=Path(args.output) if args.output else None,
        key_usage=args.key_usage,
        app_id=args.app_id,
        channel=args.channel,
        min_host_version=args.min_host_version,
        max_host_version=args.max_host_version,
        allow_empty=args.allow_empty,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
