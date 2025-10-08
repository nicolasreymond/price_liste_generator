#!/usr/bin/bash
# Script de lancement simplifié pour la génération de liste de prix

# Obtenir le répertoire du script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &> /dev/null && pwd)"

# Lancer le script principal
exec "$SCRIPT_DIR/scripts/run_list_prix.sh" "$@"
