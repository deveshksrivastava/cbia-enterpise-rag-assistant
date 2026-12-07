#!/usr/bin/env bash
# Provisions Azure OpenAI (resource group, account, GPT-4o + embeddings deployments)
# and writes the endpoint/key/deployment names into ../.env.
# Usage: ./setup.sh            (override defaults via env vars below)
set -euo pipefail

LOCATION="${LOCATION:-uksouth}"
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-enterprise-rag}"
ACCOUNT_NAME="${ACCOUNT_NAME:-aoai-enterprise-rag-$(printf '%s' "$(az account show --query id -o tsv)" | cut -c1-6)}"
CHAT_MODEL="${CHAT_MODEL:-gpt-4.1}"
CHAT_MODEL_VERSION="${CHAT_MODEL_VERSION:-2025-04-14}"
CHAT_SKU="${CHAT_SKU:-GlobalStandard}"
CHAT_CAPACITY="${CHAT_CAPACITY:-50}"          # thousands of tokens/min
EMBED_MODEL="${EMBED_MODEL:-text-embedding-3-large}"
EMBED_MODEL_VERSION="${EMBED_MODEL_VERSION:-1}"
EMBED_SKU="${EMBED_SKU:-Standard}"
EMBED_CAPACITY="${EMBED_CAPACITY:-50}"
API_VERSION="${API_VERSION:-2024-10-21}"

ENV_FILE="$(cd "$(dirname "$0")/.." && pwd)/.env"

az account show >/dev/null 2>&1 || { echo "Run 'az login' first."; exit 1; }
echo "Subscription: $(az account show --query name -o tsv)"
echo "Location: $LOCATION | RG: $RESOURCE_GROUP | Account: $ACCOUNT_NAME"

az provider register --namespace Microsoft.CognitiveServices --wait

az group create -n "$RESOURCE_GROUP" -l "$LOCATION" -o none

if ! az cognitiveservices account show -n "$ACCOUNT_NAME" -g "$RESOURCE_GROUP" >/dev/null 2>&1; then
  az cognitiveservices account create \
    -n "$ACCOUNT_NAME" -g "$RESOURCE_GROUP" -l "$LOCATION" \
    --kind OpenAI --sku S0 --custom-domain "$ACCOUNT_NAME" --yes -o none
fi

deploy() { # name model version sku capacity
  if az cognitiveservices account deployment show -n "$ACCOUNT_NAME" -g "$RESOURCE_GROUP" --deployment-name "$1" >/dev/null 2>&1; then
    echo "Deployment $1 already exists"; return
  fi
  az cognitiveservices account deployment create \
    -n "$ACCOUNT_NAME" -g "$RESOURCE_GROUP" --deployment-name "$1" \
    --model-name "$2" --model-version "$3" --model-format OpenAI \
    --sku-name "$4" --sku-capacity "$5" -o none
}
deploy "$CHAT_MODEL"  "$CHAT_MODEL"  "$CHAT_MODEL_VERSION"  "$CHAT_SKU"  "$CHAT_CAPACITY"
deploy "$EMBED_MODEL" "$EMBED_MODEL" "$EMBED_MODEL_VERSION" "$EMBED_SKU" "$EMBED_CAPACITY"

ENDPOINT="$(az cognitiveservices account show -n "$ACCOUNT_NAME" -g "$RESOURCE_GROUP" --query properties.endpoint -o tsv)"
KEY="$(az cognitiveservices account keys list -n "$ACCOUNT_NAME" -g "$RESOURCE_GROUP" --query key1 -o tsv)"

# Update only the Azure keys in .env, leave everything else untouched.
touch "$ENV_FILE"
set_env() { # key value
  if grep -q "^$1=" "$ENV_FILE"; then
    python3 - "$ENV_FILE" "$1" "$2" <<'PY'
import sys, re
path, k, v = sys.argv[1:]
lines = open(path).read().splitlines()
lines = [f"{k}={v}" if l.startswith(k + "=") else l for l in lines]
open(path, "w").write("\n".join(lines) + "\n")
PY
  else
    echo "$1=$2" >> "$ENV_FILE"
  fi
}
set_env AZURE_OPENAI_API_KEY "$KEY"
set_env AZURE_OPENAI_ENDPOINT "$ENDPOINT"
set_env AZURE_OPENAI_API_VERSION "$API_VERSION"
set_env AZURE_OPENAI_CHAT_DEPLOYMENT "$CHAT_MODEL"
set_env AZURE_OPENAI_EMBED_DEPLOYMENT "$EMBED_MODEL"

echo "Done. $ENV_FILE updated. Tear down with: ../Azure\ destroying/destroy.sh"
