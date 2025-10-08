# Générateur de Liste de Prix - Viande de Chasse

Génère automatiquement des listes de prix PDF à partir de données Excel stockées sur OneDrive.

## 🚀 Utilisation

```bash
# Vérifier la configuration
make check

# Génération standard
make generate

# Génération forcée (re-télécharge)
make generate-force

# Mode verbeux
make generate-verbose

# Test sans génération
make test
```

## ⚙️ Configuration

1. **Configurez rclone avec OneDrive :**
   ```bash
   rclone config
   ```

2. **Copiez et adaptez la configuration :**
   ```bash
   cp config/config.env.example config/config.env
   nano config/config.env
   ```

3. **Installez les dépendances Python :**
   ```bash
   pip3 install pandas openpyxl reportlab Pillow
   ```

## 📁 Structure

```text
alex/
├── generate_price_list.sh    # Script principal
├── Makefile                  # Commandes automatisées
├── scripts/
│   ├── run_list_prix.sh     # Script de génération
│   └── liste_prix.py        # Script Python
├── config/
│   └── config.env           # Configuration
├── assets/
│   └── logo.png     # Logo
├── data/
│   └── prix_viandes.xlsx    # Données Excel
└── output/
    └── *.pdf                # PDF générés
```

## 🔧 Configuration

Éditez `config/config.env` :

```bash
REMOTE="OneDrive"                    # Nom remote rclone
REMOTE_PATH="prix_viandes.xlsx"     # Fichier Excel
SHEET="Prix"                         # Feuille Excel
LOGO_FILE="assets/logo.png"  # Logo
```

## 📋 Prérequis

- **rclone** configuré avec OneDrive
- **Python 3** avec pandas, openpyxl, reportlab, Pillow
- **Bash**

## 🆘 Aide

```bash
make help    # Liste des commandes
make check   # Vérification de la configuration
```