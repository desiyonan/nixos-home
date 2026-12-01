#!/usr/bin/env bash
set -euo pipefail
umask 077

secret_prefix=clusters/cosmos/k3s
data="${1:?Usage: bash cosmos-validate-secrets.sh <secrets checkout>}/data/$secret_prefix"
root_ca="$1/public/$secret_prefix/root-ca.crt"
work=$(mktemp -d /dev/shm/cosmos-ca.XXXXXX)
trap 'find "$work" -depth -delete' EXIT

for name in bootstrap-ca server-token agent-token; do
    sops decrypt --input-type binary --output-type binary "$data/$name" >"$work/$name"
done

authorities=(server client request-header etcd/peer etcd/server)
files=(service.key)
for ca in "${authorities[@]}"; do
    files+=("$ca-ca.crt" "$ca-ca.key")
done
tar -tf "$work/bootstrap-ca" | sort | diff -u <(printf '%s\n' "${files[@]}" | sort) -
# Require regular archive entries before extraction.
tar -tvf "$work/bootstrap-ca" | awk 'substr($0, 1, 1) != "-" { bad = 1 } END { exit bad }'
mkdir "$work/tls"
tar --no-same-owner --no-same-permissions -xf "$work/bootstrap-ca" -C "$work/tls"
for ca in "${authorities[@]}"; do
    cert="$work/tls/$ca-ca.crt"
    key="$work/tls/$ca-ca.key"
    openssl verify -CAfile "$root_ca" -untrusted "$cert" "$cert" >/dev/null
    cert_public_key=$(openssl x509 -in "$cert" -pubkey -noout)
    key_public_key=$(openssl pkey -in "$key" -pubout)
    if [[ "$cert_public_key" != "$key_public_key" ]]; then
        echo "Cosmos CA certificate and key differ for $ca." >&2
        exit 1
    fi
done
openssl pkey -in "$work/tls/service.key" -check -noout >/dev/null

fingerprint=$(openssl x509 -in "$root_ca" -outform DER | sha256sum | cut -d ' ' -f1)
server_token=$(<"$work/server-token")
agent_token=$(<"$work/agent-token")
if [[ ! "$server_token" =~ ^K10${fingerprint}::server:[^[:space:]]+$ ]]; then
    echo "Cosmos server token is malformed or has a different CA fingerprint." >&2
    exit 1
fi
if [[ ! "$agent_token" =~ ^K10${fingerprint}::node:[^[:space:]]+$ ]]; then
    echo "Cosmos agent token is malformed or has a different CA fingerprint." >&2
    exit 1
fi
echo "Cosmos CA and join credentials verified."
