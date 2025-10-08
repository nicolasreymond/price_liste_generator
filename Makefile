# Makefile pour le générateur de liste de prix

.PHONY: help generate clean check backup

# Variables
CONFIG_FILE := config/config.env
BACKUP_DIR := backup
OUTPUT_DIR := output

help: ## Affiche cette aide
	@printf "\033[0;34mGénérateur de Liste de Prix - Viande de Chasse\033[0m\n"
	@printf "\n"
	@printf "\033[0;32mCommandes disponibles:\033[0m\n"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[1;33m%-15s\033[0m %s\n", $$1, $$2}'

generate: ## Génère la liste de prix
	@printf "\033[0;34m🦌 Génération de la liste de prix...\033[0m\n"
	@./generate_price_list.sh

generate-force: ## Force la régénération
	@printf "\033[0;34m🦌 Génération forcée...\033[0m\n"
	@./generate_price_list.sh --force

generate-verbose: ## Génère avec sortie détaillée
	@printf "\033[0;34m🦌 Génération en mode verbeux...\033[0m\n"
	@./generate_price_list.sh --verbose

test: ## Teste la configuration
	@printf "\033[1;33m🧪 Test de la configuration...\033[0m\n"
	@./generate_price_list.sh --dry-run

check: ## Vérifie la configuration
	@printf "\033[0;34m🔍 Vérification...\033[0m\n"
	@./generate_price_list.sh --show-config
	@command -v rclone >/dev/null 2>&1 || (printf "\033[0;31m❌ rclone manquant\033[0m\n" && exit 1)
	@command -v python3 >/dev/null 2>&1 || (printf "\033[0;31m❌ python3 manquant\033[0m\n" && exit 1)
	@test -f $(CONFIG_FILE) || (printf "\033[0;31m❌ Configuration manquante\033[0m\n" && exit 1)
	@printf "\033[0;32m✅ Configuration OK\033[0m\n"

clean: ## Nettoie les fichiers temporaires
	@printf "\033[0;34m🧹 Nettoyage...\033[0m\n"
	@find . -name "*.pyc" -delete 2>/dev/null || true
	@find . -name "__pycache__" -type d -exec rm -rf {} + 2>/dev/null || true
	@find . -name "*.tmp" -delete 2>/dev/null || true
	@printf "\033[0;32m✅ Nettoyage terminé\033[0m\n"

backup: ## Sauvegarde la configuration
	@printf "\033[0;34m💾 Sauvegarde...\033[0m\n"
	@mkdir -p $(BACKUP_DIR)
	@cp -r config $(BACKUP_DIR)/config_$(shell date +%Y%m%d_%H%M%S) 2>/dev/null || true
	@printf "\033[0;32m✅ Sauvegarde terminée\033[0m\n"

# Raccourcis
run: generate ## Alias pour generate
pdf: generate ## Alias pour generate