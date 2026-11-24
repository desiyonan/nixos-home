"""Update the existing DNS-only A record for the s01 PPPoE interface."""

import http.client
import ipaddress
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import urlencode


INTERFACE = "nr-ppp0"
NAME = "s01.dnfn.tech"
IDENTIFIER = re.compile(r"[0-9a-f]{32}", re.ASCII)
MAX_RESPONSE = 1024 * 1024


class UpdateError(Exception):
    """A diagnostic safe to send to the journal."""


def public_address():
    try:
        interfaces = json.loads(subprocess.run(
            ["ip", "-j", "-4", "address", "show"], check=True, capture_output=True,
            text=True, timeout=5,
        ).stdout)
        addresses = set()
        for interface in interfaces:
            if interface["ifname"] != INTERFACE:
                continue
            for entry in interface["addr_info"]:
                if (entry.get("family") != "inet" or entry.get("scope") != "global"
                        or any(entry.get(flag) for flag in ("tentative", "dadfailed", "deprecated"))
                        or entry.get("valid_life_time") == 0
                        or entry.get("preferred_life_time") == 0):
                    continue
                try:
                    local = entry.get("local")
                    if not isinstance(local, str):
                        continue
                    address = ipaddress.IPv4Address(local)
                except ipaddress.AddressValueError:
                    continue
                if address.is_global and not (address.is_multicast or address.is_reserved):
                    addresses.add(str(address))
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError):
        raise UpdateError("could not read IPv4 addresses from ip") from None
    if len(addresses) > 1:
        print(f"Skipping DDNS: multiple public IPv4 addresses on {INTERFACE}")
    elif not addresses:
        print(f"Skipping DDNS: no usable public IPv4 address on {INTERFACE}")
    else:
        return addresses.pop()
    return None


def read_credentials():
    try:
        path = Path(os.environ["CREDENTIALS_DIRECTORY"]) / "cloudflare"
        data = json.loads(path.read_text(encoding="utf-8"))
        zone, token = data["zone_id"], data["api_token"]
        if not IDENTIFIER.fullmatch(zone) or not re.fullmatch(r"[A-Za-z0-9_-]+", token):
            raise ValueError
        return zone, token
    except (OSError, KeyError, TypeError, ValueError):
        raise UpdateError("missing or invalid Cloudflare credential (expected zone_id and api_token)") from None


def request(method, path, token, content=None):
    connection = http.client.HTTPSConnection("api.cloudflare.com", timeout=10)
    headers = {"Authorization": f"Bearer {token}", "Accept": "application/json"}
    body = None
    if content is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps({"content": content}).encode()
    try:
        connection.request(method, path, body=body, headers=headers)
        response = connection.getresponse()
        if response.status != 200:
            raise UpdateError(f"Cloudflare {method} returned HTTP {response.status}")
        raw = response.read(MAX_RESPONSE + 1)
        if len(raw) > MAX_RESPONSE:
            raise UpdateError(f"Cloudflare {method} response exceeded the size limit")
        payload = json.loads(raw)
    except TimeoutError:
        raise UpdateError(f"Cloudflare {method} timed out") from None
    except (OSError, http.client.HTTPException, ValueError, RecursionError):
        raise UpdateError(f"Cloudflare {method} transport or JSON response failed") from None
    finally:
        connection.close()
    if (not isinstance(payload, dict) or payload.get("success") is not True
            or payload.get("errors") != [] or "result" not in payload):
        raise UpdateError(f"Cloudflare {method} did not report success")
    return payload


def valid_record(record):
    if not isinstance(record, dict):
        return False
    if (record.get("name") != NAME or record.get("type") != "A"
            or record.get("proxied") is not False
            or not isinstance(record.get("id"), str) or not IDENTIFIER.fullmatch(record["id"])
            or type(record.get("ttl")) is not int or record["ttl"] < 1
            or not isinstance(record.get("content"), str)):
        return False
    try:
        ipaddress.IPv4Address(record["content"])
    except ipaddress.AddressValueError:
        return False
    return True


def update_record(address, zone, token):
    path = f"/client/v4/zones/{zone}/dns_records"
    query = urlencode({"type": "A", "name.exact": NAME, "page": 1, "per_page": 2})
    # Include proxied records in the lookup so they also count toward ambiguity.
    listing = request("GET", f"{path}?{query}", token)
    records = listing["result"]
    info = listing.get("result_info")
    if (not isinstance(records, list) or len(records) != 1 or not isinstance(info, dict)
            or any(type(info.get(key)) is not int or info[key] != 1
                   for key in ("count", "page", "total_pages"))
            or info.get("cursor") or not valid_record(records[0])):
        raise UpdateError(f"Cloudflare did not return exactly one existing DNS-only A record for {NAME}")
    record = records[0]
    if record["content"] == address:
        print(f"Cloudflare A record for {NAME} is unchanged")
        return

    updated = request("PATCH", f"{path}/{record['id']}", token, address)["result"]
    if (not valid_record(updated) or updated["id"] != record["id"]
            or updated["content"] != address or updated["ttl"] != record["ttl"]):
        raise UpdateError(f"Cloudflare PATCH response did not confirm the updated DNS-only A record for {NAME}")
    print(f"Updated Cloudflare A record for {NAME}")


def main():
    try:
        address = public_address()
        if address is not None:
            update_record(address, *read_credentials())
    except UpdateError as error:
        print(f"DDNS failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
