#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# Script de génération automatique de liste de prix viande de chasse
# Télécharge Excel depuis OneDrive et génère un PDF formaté
# =============================================================================

# Configuration par défaut
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)"
readonly DEFAULT_CONFIG_FILE="$SCRIPT_DIR/config/config.env"
readonly LOG_DIR="$SCRIPT_DIR/logs"
readonly LOG_FILE="$LOG_DIR/generate_$(date +%Y%m%d).log"

# Couleurs pour l'affichage
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly NC='\033[0m' # No Color

# Création du dossier de logs
mkdir -p "$LOG_DIR"

# Fonction d'affichage avec couleurs et logging
log_info() { 
    echo -e "${BLUE}ℹ️  $*${NC}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') [INFO] $*" >> "$LOG_FILE"
}
log_success() { 
    echo -e "${GREEN}✅ $*${NC}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') [SUCCESS] $*" >> "$LOG_FILE"
}
log_warning() { 
    echo -e "${YELLOW}⚠️  $*${NC}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') [WARNING] $*" >> "$LOG_FILE"
}
log_error() { 
    echo -e "${RED}❌ $*${NC}" >&2
    echo "$(date '+%Y-%m-%d %H:%M:%S') [ERROR] $*" >> "$LOG_FILE"
}

# Fonction d'aide
show_help() {
    cat << EOF
🦌 Générateur de liste de prix viande de chasse

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -c, --config FILE    Fichier de configuration (défaut: config.env)
    -r, --remote NAME    Nom du remote rclone (défaut: OneDrive)
    -p, --path PATH      Chemin du fichier Excel dans le remote
    -s, --sheet NAME     Nom de la feuille Excel (défaut: Prix)
    -l, --logo FILE      Chemin du logo PNG
    -o, --output FILE    Nom du PDF de sortie
    -f, --force          Forcer le téléchargement même si le fichier local existe
    -d, --dry-run        Mode simulation (ne génère pas le PDF)
    -v, --verbose        Mode verbeux
    -h, --help           Afficher cette aide

EXEMPLES:
    $0                           # Utilise la configuration par défaut
    $0 -r "GoogleDrive" -p "data/prix.xlsx"
    $0 --config custom.env --verbose
    $0 --dry-run                 # Teste sans générer le PDF

CONFIGURATION:
    Créez un fichier config.env avec:
    REMOTE="OneDrive"
    REMOTE_PATH="prix_viandes.xlsx"
    SHEET="Prix"
    LOGO_FILE="logo.png"
    OUTPUT_NAME="Liste_prix_viande_de_chasse.pdf"
    PYTHON_SCRIPT="liste_prix.py"
EOF
}

# Fonction de chargement de la configuration
load_config() {
    local config_file="${1:-$DEFAULT_CONFIG_FILE}"
    
    # Configuration par défaut
    REMOTE="${REMOTE:-OneDrive}"
    REMOTE_PATH="${REMOTE_PATH:-prix_viandes.xlsx}"
    LOCAL_FOLDER="${LOCAL_FOLDER:-$SCRIPT_DIR}"
    SHEET="${SHEET:-Prix}"
    LOGO_FILE="${LOGO_FILE:-logo.png}"
    OUTPUT_NAME="${OUTPUT_NAME:-Liste_prix_viande_de_chasse.pdf}"
    PYTHON_SCRIPT="${PYTHON_SCRIPT:-liste_prix.py}"
    PYTHON="${PYTHON:-python3}"
    
    # Chargement du fichier de config si il existe
    if [[ -f "$config_file" ]]; then
        log_info "Chargement de la configuration: $config_file"
        # shellcheck source=/dev/null
        source "$config_file"
    else
        log_warning "Fichier de configuration non trouvé: $config_file"
        log_info "Utilisation de la configuration par défaut"
    fi
    
    # Variables dérivées
    LOCAL_XLSX="$LOCAL_FOLDER/data/$(basename "$REMOTE_PATH")"
    LOGO="$LOCAL_FOLDER/$LOGO_FILE"
    OUTPUT="$LOCAL_FOLDER/output/$OUTPUT_NAME"
    SCRIPT="$LOCAL_FOLDER/$PYTHON_SCRIPT"
}

# Fonction de validation des prérequis
check_prerequisites() {
    local errors=0
    
    log_info "Vérification des prérequis..."
    
    # Vérification de rclone
    if ! command -v rclone &> /dev/null; then
        log_error "rclone n'est pas installé"
        ((errors++))
    fi
    
    # Vérification de Python
    if ! command -v "$PYTHON" &> /dev/null; then
        log_error "Python ($PYTHON) n'est pas trouvé"
        ((errors++))
    fi
    
    # Vérification du script Python
    if [[ ! -f "$SCRIPT" ]]; then
        log_error "Script Python non trouvé: $SCRIPT"
        ((errors++))
    fi
    
    # Vérification du dossier local
    if [[ ! -d "$LOCAL_FOLDER" ]]; then
        log_warning "Création du dossier local: $LOCAL_FOLDER"
        mkdir -p "$LOCAL_FOLDER"
    fi
    
    # Vérification du logo (optionnel)
    if [[ ! -f "$LOGO" ]]; then
        log_warning "Logo non trouvé: $LOGO (un placeholder sera utilisé)"
    fi
    
    return $errors
}

# Fonction de vérification du fichier distant
check_remote_file() {
    log_info "Vérification du fichier dans $REMOTE:$REMOTE_PATH"
    
    if ! rclone ls "$REMOTE:$REMOTE_PATH" &>/dev/null; then
        log_error "Fichier $REMOTE_PATH non trouvé dans $REMOTE"
        
        log_info "Contenu du remote $REMOTE:"
        if ! rclone ls "$REMOTE:" 2>/dev/null | head -20; then
            log_error "Impossible de lister le contenu de $REMOTE"
            log_info "Remotes disponibles:"
            rclone listremotes || true
        fi
        return 1
    fi
    
    # Affichage des informations du fichier
    local file_info
    file_info=$(rclone lsl "$REMOTE:$REMOTE_PATH" 2>/dev/null || echo "Info non disponible")
    log_success "Fichier trouvé: $file_info"
}

# Fonction de téléchargement
download_file() {
    local force_download="${1:-false}"
    
    if [[ -f "$LOCAL_XLSX" ]] && [[ "$force_download" != "true" ]]; then
        local local_size local_date remote_info
        local_size=$(stat -f%z "$LOCAL_XLSX" 2>/dev/null || stat -c%s "$LOCAL_XLSX" 2>/dev/null || echo "0")
        local_date=$(stat -f%m "$LOCAL_XLSX" 2>/dev/null || stat -c%Y "$LOCAL_XLSX" 2>/dev/null || echo "0")
        
        log_info "Fichier local existant ($(numfmt --to=iec $local_size), $(date -d @$local_date 2>/dev/null || date -r $local_date))"
        
        # Comparaison avec le fichier distant
        remote_info=$(rclone lsl "$REMOTE:$REMOTE_PATH" 2>/dev/null || echo "")
        if [[ -n "$remote_info" ]]; then
            local remote_size
            remote_size=$(echo "$remote_info" | awk '{print $1}')
            if [[ "$local_size" == "$remote_size" ]]; then
                log_success "Le fichier local est à jour (même taille)"
                return 0
            else
                log_warning "Taille différente (local: $local_size, remote: $remote_size)"
            fi
        fi
    fi
    
    log_info "Téléchargement via rclone: $REMOTE:$REMOTE_PATH → $LOCAL_XLSX"
    
    # Backup du fichier existant
    if [[ -f "$LOCAL_XLSX" ]]; then
        local backup="$LOCAL_XLSX.backup.$(date +%Y%m%d_%H%M%S)"
        cp "$LOCAL_XLSX" "$backup"
        log_info "Backup créé: $backup"
    fi
    
    # Téléchargement avec barre de progression
    if [[ "${VERBOSE:-false}" == "true" ]]; then
        rclone copyto "$REMOTE:$REMOTE_PATH" "$LOCAL_XLSX" --progress
    else
        rclone copyto "$REMOTE:$REMOTE_PATH" "$LOCAL_XLSX"
    fi
    
    log_success "Téléchargement terminé: $LOCAL_XLSX"
}

# Fonction de génération du PDF
generate_pdf() {
    log_info "Génération du PDF..."
    
    # Création du dossier de sortie
    mkdir -p "$(dirname "$OUTPUT")"
    
    # Construction de la commande
    local cmd=("$PYTHON" "$SCRIPT" "$LOCAL_XLSX")
    cmd+=(--sheet "$SHEET")
    
    if [[ -f "$LOGO" ]]; then
        cmd+=(--logo "$LOGO")
    fi
    
    cmd+=(--output "$(basename "$OUTPUT")")
    
    if [[ "${VERBOSE:-false}" == "true" ]]; then
        cmd+=(--verbose)
    fi
    
    # Affichage de la commande en mode verbeux
    if [[ "${VERBOSE:-false}" == "true" ]]; then
        log_info "Commande: ${cmd[*]}"
    fi
    
    # Exécution dans le bon dossier
    (
        cd "$LOCAL_FOLDER"
        "${cmd[@]}"
    )
    
    if [[ -f "$OUTPUT" ]]; then
        local pdf_size
        pdf_size=$(stat -f%z "$OUTPUT" 2>/dev/null || stat -c%s "$OUTPUT" 2>/dev/null || echo "0")
        log_success "PDF généré: $OUTPUT ($(numfmt --to=iec $pdf_size))"
        
        # Ouverture automatique du PDF (optionnel)
        if command -v open &> /dev/null; then
            log_info "Ouverture du PDF..."
            open "$OUTPUT" || true
        elif command -v xdg-open &> /dev/null; then
            log_info "Ouverture du PDF..."
            xdg-open "$OUTPUT" || true
        fi
    else
        log_error "Échec de la génération du PDF"
        return 1
    fi
}

# Fonction de création d'un fichier de configuration exemple
create_sample_config() {
    local config_file="$DEFAULT_CONFIG_FILE"
    
    if [[ -f "$config_file" ]]; then
        log_warning "Le fichier de configuration existe déjà: $config_file"
        return 1
    fi
    
    cat > "$config_file" << 'EOF'
# Configuration pour le générateur de liste de prix
# Copiez ce fichier et adaptez les valeurs selon vos besoins

# Configuration rclone
REMOTE="OneDrive"
REMOTE_PATH="prix_viandes.xlsx"

# Configuration locale
SHEET="Prix"
LOGO_FILE="logo.png"
OUTPUT_NAME="Liste_prix_viande_de_chasse.pdf"
PYTHON_SCRIPT="liste_prix.py"
PYTHON="python3"

# Options avancées
# FORCE_DOWNLOAD="false"
# VERBOSE="false"
EOF
    
    log_success "Fichier de configuration créé: $config_file"
    log_info "Éditez ce fichier selon vos besoins"
}

# Fonction principale
main() {
    local config_file="$DEFAULT_CONFIG_FILE"
    local force_download="false"
    local dry_run="false"
    local show_config="false"
    
    # Analyse des arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -c|--config)
                config_file="$2"
                shift 2
                ;;
            -r|--remote)
                REMOTE="$2"
                shift 2
                ;;
            -p|--path)
                REMOTE_PATH="$2"
                shift 2
                ;;
            -s|--sheet)
                SHEET="$2"
                shift 2
                ;;
            -l|--logo)
                LOGO_FILE="$2"
                shift 2
                ;;
            -o|--output)
                OUTPUT_NAME="$2"
                shift 2
                ;;
            -f|--force)
                force_download="true"
                shift
                ;;
            -d|--dry-run)
                dry_run="true"
                shift
                ;;
            -v|--verbose)
                VERBOSE="true"
                shift
                ;;
            --show-config)
                show_config="true"
                shift
                ;;
            --create-config)
                create_sample_config
                exit 0
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                log_error "Option inconnue: $1"
                show_help
                exit 1
                ;;
        esac
    done
    
    # Chargement de la configuration
    load_config "$config_file"
    
    # Affichage de la configuration si demandé
    if [[ "$show_config" == "true" ]]; then
        echo "Configuration actuelle:"
        echo "  Remote: $REMOTE:$REMOTE_PATH"
        echo "  Local: $LOCAL_XLSX"
        echo "  Sheet: $SHEET"
        echo "  Logo: $LOGO"
        echo "  Output: $OUTPUT"
        echo "  Script: $SCRIPT"
        exit 0
    fi
    
    # Vérification des prérequis
    if ! check_prerequisites; then
        log_error "Prérequis non satisfaits"
        exit 1
    fi
    
    # Vérification du fichier distant
    if ! check_remote_file; then
        exit 1
    fi
    
    # Téléchargement
    if ! download_file "$force_download"; then
        log_error "Échec du téléchargement"
        exit 1
    fi
    
    # Mode dry-run
    if [[ "$dry_run" == "true" ]]; then
        log_warning "Mode dry-run: arrêt avant la génération du PDF"
        log_info "Le fichier a été téléchargé avec succès: $LOCAL_XLSX"
        exit 0
    fi
    
    # Génération du PDF
    if ! generate_pdf; then
        log_error "Échec de la génération du PDF"
        exit 1
    fi
    
    log_success "🎉 Processus terminé avec succès!"
    log_info "📄 PDF généré: $OUTPUT"
}

# Gestion des signaux
trap 'log_error "Script interrompu"; exit 130' INT TERM

# Point d'entrée
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi