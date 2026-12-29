
#!/usr/bin/env bash
#
# Obtains a Vault-signed SSH certificate and installs it locally.
#
# Usage:
#   vault-sign
#   vault-sign --user someoneelse --role otherrole
#   vault-sign --key /mnt/c/Users/xxx/.ssh/id_ed25519
#   vault-sign --force-login
#   vault-sign --validate-principal
#
# Environment variables:
#   VAULT_ADDR
#   VAULT_NAMESPACE
#   VAULT_SSH_MOUNT
#   VAULT_SSH_ROLE
#   VAULT_SSH_USER
#   VAULT_AUTH_PATH
#   VAULT_SSH_KEY
#   VAULT_CACERT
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
VAULT_CACERT="${VAULT_CACERT:-${HOME}/.config/vault/vault-ca.pem}"

FORCE_LOGIN=false
VALIDATE_PRINCIPAL=false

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

log_warn() {
    printf '\033[0;33m[WARN]\033[0m %s\n' "$*" >&2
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
  --vault-addr URL       Vault server address
  --namespace NS         Vault namespace
  --mount MOUNT          SSH secrets engine mount
  --role ROLE            SSH signing role
  --user USER            SSH certificate principal
  --auth-path PATH       Vault OIDC auth mount
  --key PATH             SSH private or public key path
  --ca-cert PATH         Vault CA certificate path
  --force-login          Force OIDC login
  --validate-principal   Require expected principal in certificate
  -h, --help             Display this help

Environment variables:
  VAULT_ADDR
  VAULT_NAMESPACE
  VAULT_SSH_MOUNT
  VAULT_SSH_ROLE
  VAULT_SSH_USER
  VAULT_AUTH_PATH
  VAULT_SSH_KEY
  VAULT_CACERT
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
        --ca-cert)
            require_value "$@"
            VAULT_CACERT="$2"
            shift 2
            ;;
        --force-login)
            FORCE_LOGIN=true
            shift
            ;;
        --validate-principal)
            VALIDATE_PRINCIPAL=true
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

# --- Normalize paths --------------------------------------------------------

KEY_PATH="${KEY_PATH/#\~/$HOME}"
VAULT_CACERT="${VAULT_CACERT/#\~/$HOME}"

# Accept private key or .pub path.
if [[ "$KEY_PATH" == *.pub ]]; then
    KEY_PATH="${KEY_PATH%.pub}"
fi

PUB_PATH="${KEY_PATH}.pub"
CERT_PATH="${KEY_PATH}-cert.pub"

export VAULT_ADDR

# --- 0. Sanity checks -------------------------------------------------------

check_dependencies() {
    local cmd

    for cmd in vault ssh-keygen mktemp grep awk sed; do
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

    if [[ -f "$VAULT_CACERT" ]]; then
        export VAULT_CACERT
        log_info "Using Vault CA certificate: $VAULT_CACERT"
    else
        log_warn "Vault CA certificate not found: $VAULT_CACERT"
        log_info "Using system CA certificates."
        unset VAULT_CACERT
    fi

    log_info "Checking SSH private key..."
    log_info "Enter your SSH key passphrase if requested."

    # Keep stderr attached to the terminal so OpenSSH can
    # display its passphrase prompt and permission errors.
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

# --- 2. Sign public key ------------------------------------------------------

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

log_success "Certificate type validated"

# Check expected principal (optional).
if [[ "$VALIDATE_PRINCIPAL" == true ]]; then

    log_info "Validating certificate principal..."

    if ! awk -v user="$USER" '
        /^Principals:$/ {
            in_principals = 1
            next
        }

        in_principals && /^[^[:space:]]/ {
            in_principals = 0
        }

        in_principals {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "")
            if ($0 == user) {
                found = 1
            }
        }

        END {
            exit !found
        }
    ' <<< "$CERT_INFO"; then
        die "Certificate does not contain expected principal: $USER"
    fi

    log_success "Certificate principal validated"

else
    log_info "Principal validation skipped"
fi

# Verify certificate public key matches requested SSH key.

EXPECTED_FP="$(
    ssh-keygen -lf "$PUB_PATH" -E sha256 |
    awk '{print $2}'
)"

CERT_FP="$(
    ssh-keygen -Lf "$TMP_CERT" -E sha256 |
    awk '/^[[:space:]]*Public key:/ {
        print $NF
    }'
)"

if [[ -z "$EXPECTED_FP" || -z "$CERT_FP" ]]; then
    die "Could not extract SSH public-key fingerprints."
fi

if [[ "$EXPECTED_FP" != "$CERT_FP" ]]; then
    log_error "Expected fingerprint: $EXPECTED_FP"
    log_error "Certificate fingerprint: $CERT_FP"
    die "Certificate public key does not match the requested SSH key."
fi

log_success "Certificate public-key fingerprint validated"

# --- 5. Install certificate atomically -------------------------------------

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
