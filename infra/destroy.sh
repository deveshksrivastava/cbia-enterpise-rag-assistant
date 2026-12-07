#!/usr/bin/env bash
# Deletes the resource group (and everything in it) and purges the soft-deleted
# Azure OpenAI account so its name/quota is released.
# Usage: ./destroy.sh [-y]
set -euo pipefail

LOCATION="${LOCATION:-uksouth}"
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-enterprise-rag}"

az account show >/dev/null 2>&1 || { echo "Run 'az login' first."; exit 1; }
echo "Subscription: $(az account show --query name -o tsv)"

if ! az group show -n "$RESOURCE_GROUP" >/dev/null 2>&1; then
  echo "Resource group $RESOURCE_GROUP not found; nothing to delete."; exit 0
fi

ACCOUNTS="$(az cognitiveservices account list -g "$RESOURCE_GROUP" --query '[].name' -o tsv)"
echo "Will DELETE resource group '$RESOURCE_GROUP' containing:"
az resource list -g "$RESOURCE_GROUP" --query '[].{name:name,type:type}' -o table

if [[ "${1:-}" != "-y" ]]; then
  read -r -p "Type the resource group name to confirm: " ans
  [[ "$ans" == "$RESOURCE_GROUP" ]] || { echo "Aborted."; exit 1; }
fi

az group delete -n "$RESOURCE_GROUP" --yes
for a in $ACCOUNTS; do
  az cognitiveservices account purge -n "$a" -g "$RESOURCE_GROUP" -l "$LOCATION" || true
done
echo "Destroyed. Local .env still holds the old (now invalid) Azure values."
