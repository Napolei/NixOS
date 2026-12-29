
#!/usr/bin/env bash
#
# Obtains a Vault-signed SSH certificate and installs it locally.
#
# Supports Windows SSH keys mounted through WSL (/mnt/c).
# Prompts interactively for the SSH private key passphrase when required.
#
# Usage:
#   vault-sign
#   vault-sign --user someoneelse --role otherrole
#   vault-sign --key /mnt/c/Users/xxx/.ssh/id_ed25519
#   vault-sign --force-login
#
# Environment variables:
#   VAULT_ADDR
#   VAULT_NAMESPACE
#   VAULT_SSH_MOUNT
#   VAULT_SSH_ROLE
#   VAULT_SSH_USER
#   VAULT_AUTH_PATH
#   VAULT_SSH_KEY
#

set -Eeuo pipefail

# --- Configuration ----------------------------------------------------------

VAULT_ADDR="${VAULT_ADDR:-https://vault.example.lu}"
NAMESPACE="${VAULT_NAMESPACE:-INFRATEST/prod}"
MOUNT="${VAULT_SSH_MOUNT:-ssh}"
ROLE="${VAULT_SSH_ROLE:-gcru}"
USER="${VAULT_SSH_USER:-gcru}"
AUTH_PATH="${VAULT_AUTH_PATH:-tam}"
KEY_PATH="${VAULT_SSH_KEY:-${HOME}/.ssh/id_ed25519}"

FORCE_LOGIN=false

# --- Runtime variables ------------------------------------------------------

PUB_PATH=""
CERT_PATH=""
TMP_CERT=""

# --- Logging ----------------------------------------------------------------

log_info() {
    printf '\033[0;36m[INFO]\033[0m %s\n' "$*"
}

log_success() {
    printf '\033[0;32m[ OK ]\033[0m %s\n' "$*"
}

log_error() {
    printf '\033[0;31m[ERROR]\033[0m %s\n' "$*" >&2
}

die() {
    log_error "$*"
    exit 1
}

# --- Cleanup ----------------------------------------------------------------

cleanup() {
    if [[ -n "${TMP_CERT:-}" && -f "$TMP_CERT" ]]; then
        rm -f -- "$TMP_CERT"
    fi
}

trap cleanup EXIT

# --- Error handling ---------------------------------------------------------

on_error() {
    local exit_code=$?
    log_error "Unexpected failure at line ${BASH_LINENO[0]:-unknown} (exit code: ${exit_code})"
    exit "$exit_code"
}

trap on_error ERR

# --- Argument parsing -------------------------------------------------------

usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --vault-addr URL     Vault server address
  --namespace NS       Vault namespace
  --mount MOUNT        SSH secrets engine mount
  --role ROLE          SSH signing role
  --user USER          SSH certificate principal
  --auth-path PATH     Vault OIDC auth mount
  --key PATH           SSH private or public key path
  --force-login        Force OIDC login
  -h, --help           Display this help

Environment variables:
  VAULT_ADDR
  VAULT_NAMESPACE
  VAULT_SSH_MOUNT
  VAULT_SSH_ROLE
  VAULT_SSH_USER
  VAULT_AUTH_PATH
  VAULT_SSH_KEY
EOF
}

require_value() {
    if [[ $# -lt 2 || -z "$2" ]]; then
        die "Option $1 requires a value."
    fi
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --vault-addr)
            require_value "$@"
            VAULT_ADDR="$2"
            shift 2
            ;;
        --namespace)
            require_value "$@"
            NAMESPACE="$2"
            shift 2
            ;;
        --mount)
            require_value "$@"
            MOUNT="$2"
            shift 2
            ;;
        --role)
            require_value "$@"
            ROLE="$2"
            shift 2
            ;;
        --user)
            require_value "$@"
            USER="$2"
            shift 2
            ;;
        --auth-path)
            require_value "$@"
            AUTH_PATH="$2"
            shift 2
            ;;
        --key)
            require_value "$@"
            KEY_PATH="$2"
            shift 2
            ;;
        --force-login)
            FORCE_LOGIN=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown argument: $1"
            ;;
    esac
done

# --- Normalize key paths ----------------------------------------------------

KEY_PATH="${KEY_PATH/#\~/$HOME}"

# Accept either the private key or its .pub file.
if [[ "$KEY_PATH" == *.pub ]]; then
    KEY_PATH="${KEY_PATH%.pub}"
fi

PUB_PATH="${KEY_PATH}.pub"
CERT_PATH="${KEY_PATH}-cert.pub"

export VAULT_ADDR

# --- 0. Sanity checks -------------------------------------------------------

check_dependencies() {
    local cmd

    for cmd in vault ssh-keygen mktemp; do
        command -v "$cmd" >/dev/null 2>&1 ||
            die "Required command not found: $cmd"
    done
}

validate_configuration() {
    [[ -n "$VAULT_ADDR" ]] ||
        die "VAULT_ADDR cannot be empty."

    [[ -n "$NAMESPACE" ]] ||
        die "Namespace cannot be empty."

    [[ -n "$MOUNT" ]] ||
        die "SSH mount cannot be empty."

    [[ -n "$ROLE" ]] ||
        die "SSH role cannot be empty."

    [[ -n "$USER" ]] ||
        die "SSH principal cannot be empty."

    [[ -n "$AUTH_PATH" ]] ||
        die "OIDC auth path cannot be empty."

    [[ -f "$KEY_PATH" ]] ||
        die "Private key not found: $KEY_PATH"

    [[ -f "$PUB_PATH" ]] ||
        die "Public key not found: $PUB_PATH"

    [[ -r "$KEY_PATH" ]] ||
        die "Private key is not readable: $KEY_PATH"

    [[ -r "$PUB_PATH" ]] ||
        die "Public key is not readable: $PUB_PATH"

    # IMPORTANT:
    # Do not redirect stderr here.
    # ssh-keygen needs access to the terminal to request
    # the private key passphrase interactively.

    log_info "Checking SSH private key..."
    log_info "Enter your SSH key passphrase if requested."

    if ! ssh-keygen -y -f "$KEY_PATH" >/dev/null; then
        die "Cannot read or unlock private key: $KEY_PATH"
    fi

    log_success "SSH private key successfully unlocked."
}

check_dependencies
validate_configuration

log_info "Vault address : $VAULT_ADDR"
log_info "Namespace     : $NAMESPACE"
log_info "SSH mount     : $MOUNT"
log_info "SSH role      : $ROLE"
log_info "Principal     : $USER"
log_info "SSH key       : $KEY_PATH"

# --- 1. Vault authentication ------------------------------------------------

authenticate_vault() {
    unset VAULT_NAMESPACE

    if [[ "$FORCE_LOGIN" == false ]] &&
        vault token lookup >/dev/null 2>&1; then

        log_info "Using existing Vault token"

    else

        log_info "Starting Vault OIDC authentication..."

        vault login -method=oidc "-path=${AUTH_PATH}" ||
            die "Vault OIDC login failed."
    fi

    export VAULT_NAMESPACE="$NAMESPACE"
}

authenticate_vault

# --- 2. Sign the public key -------------------------------------------------

log_info "Requesting SSH certificate from Vault..."

SIGNED_KEY=""

if ! SIGNED_KEY=$(
    vault write -field=signed_key \
        "${MOUNT}/sign/${ROLE}" \
        "public_key=@${PUB_PATH}" \
        "valid_principals=${USER}" \
        "cert_type=user"
); then
    die "Signing failed against ${NAMESPACE}/${MOUNT}/sign/${ROLE}"
fi

[[ -n "${SIGNED_KEY//[[:space:]]/}" ]] ||
    die "Vault returned an empty certificate."

# --- 3. Prepare temporary certificate ---------------------------------------

log_info "Preparing certificate..."

CERT_DIR="$(dirname "$CERT_PATH")"

[[ -d "$CERT_DIR" ]] ||
    die "Certificate directory does not exist: $CERT_DIR"

TMP_CERT="$(mktemp "${CERT_PATH}.XXXXXX")" ||
    die "Could not create temporary certificate file."

chmod 600 "$TMP_CERT"

# Write UTF-8 without BOM and with LF line endings.
printf '%s\n' "$SIGNED_KEY" > "$TMP_CERT"

# --- 4. Validate certificate ------------------------------------------------

log_info "Validating SSH certificate..."

CERT_INFO=""

if ! CERT_INFO="$(ssh-keygen -L -f "$TMP_CERT" 2>&1)"; then
    die "Vault returned an invalid SSH certificate: $CERT_INFO"
fi

# Check certificate type.
if ! grep -Eq '^[[:space:]]*Type: .* user certificate$' <<< "$CERT_INFO"; then
    die "Certificate is not a user certificate."
fi

# Check expected principal.
if ! awk -v user="$USER" '
    /^Principals:$/ {
        in_principals = 1
        next
    }

    /^[^[:space:]]/ {
        in_principals = 0
    }

    in_principals && $0 == "        " user {
        found = 1
    }

    END {
        exit !found
    }
' <<< "$CERT_INFO"; then
    die "Certificate does not contain expected principal: $USER"
fi

# Check that the certificate belongs to the requested public key.
EXPECTED_FP="$(ssh-keygen -lf "$PUB_PATH" | awk '{print $2}')"
CERT_FP="$(awk '/^Public key: / {print $3}' <<< "$CERT_INFO")"

if [[ -z "$EXPECTED_FP" || -z "$CERT_FP" || "$EXPECTED_FP" != "$CERT_FP" ]]; then
    die "Certificate public key does not match the requested SSH key."
fi

log_success "SSH certificate validation passed"

# --- 5. Install certificate atomically --------------------------------------

log_info "Installing SSH certificate..."

mv -f -- "$TMP_CERT" "$CERT_PATH" ||
    die "Could not install certificate: $CERT_PATH"

TMP_CERT=""

log_success "Certificate written to $CERT_PATH"

# --- 6. Report ---------------------------------------------------------------

echo
echo "$CERT_INFO" | grep -A3 -E 'Valid:|Principals:|Extensions:' || true

echo
echo "$CERT_INFO" | grep 'Valid:' | sed 's/^[[:space:]]*//' || true

echo
log_success "SSH certificate successfully installed."
