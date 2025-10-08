#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Générateur de PDF pour listes de prix de viande de chasse.
Lit un fichier Excel et génère un PDF formaté en colonnes avec logo.
"""

import argparse
import os
import sys
import pandas as pd
from datetime import datetime
from reportlab.pdfgen import canvas
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.units import mm
from reportlab.lib import utils
from reportlab.pdfbase.pdfmetrics import stringWidth
from reportlab.lib.colors import black, darkgrey
import logging

# Configuration par défaut
CATEGORIES_ORDER = ["Sanglier", "Cerf", "Chevreuil", "Chamois"]
TITLE_TEXT = "Liste des prix – Viande de chasse"
FOOTER_TEXT = "Prix au kilo – sous réserve de disponibilité"
SHEET_DEFAULT = "Prix"

# Configuration du logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

def extract_categories(df):
    """
    Extrait les catégories uniques du DataFrame dans l'ordre d'apparition.
    
    Args:
        df (pandas.DataFrame): DataFrame contenant les données
        
    Returns:
        list: Liste des catégories trouvées
        
    Raises:
        ValueError: Si aucune colonne de catégorie n'est trouvée
    """
    possible_names = {"animal", "categorie", "catégorie", "cat", "category"}
    col_animal = next(
        (c for c in df.columns if str(c).strip().lower() in possible_names), 
        None
    )
    
    if not col_animal:
        available_cols = ", ".join(df.columns)
        raise ValueError(
            f"Colonne Animal/Categorie non trouvée. Colonnes disponibles: {available_cols}"
        )
    
    logging.info(f"Colonne catégorie trouvée: '{col_animal}'")
    
    seen = []
    for v in df[col_animal]:
        v = str(v).strip()
        if v and v.lower() not in {"nan", "none", ""} and v not in seen:
            seen.append(v)
    
    logging.info(f"Catégories trouvées: {seen}")
    return seen


def format_price(value):
    """
    Formate un prix au format suisse '25 CHF'.
    
    Args:
        value: Valeur numérique ou chaîne à formater
        
    Returns:
        str: Prix formaté
    """
    if pd.isna(value):
        return "N/A"
        
    try:
        f = float(value)
        if f < 0:
            return "N/A"
        return f"{int(round(f))}.–"
    except (ValueError, TypeError):
        s = str(value).strip()
        if not s or s.lower() in {"nan", "none"}:
            return "N/A"
        return s if s.endswith(" CHF") else f"{s} CHF"

def truthy(v):
    """
    Interprète la colonne Actif avec différents formats possibles.
    
    Args:
        v: Valeur à évaluer
        
    Returns:
        bool: True si la valeur indique "actif"
    """
    if pd.isna(v):
        return False
    s = str(v).strip().lower()
    true_values = {"1", "true", "vrai", "yes", "oui", "y", "o", "x", "✓", "ok", "on"}
    return s in true_values

def draw_centered_image(c, img_path, cx, top_y, max_w, max_h):
    """
    Dessine une image centrée ou un placeholder si l'image n'existe pas.
    
    Args:
        c: Canvas ReportLab
        img_path: Chemin vers l'image
        cx: Centre X
        top_y: Position Y du haut
        max_w: Largeur maximale
        max_h: Hauteur maximale
    """
    if img_path and os.path.exists(img_path):
        try:
            img = utils.ImageReader(img_path)
            iw, ih = img.getSize()
            ratio = min(max_w / iw, max_h / ih)
            w, h = iw * ratio, ih * ratio
            x = cx - w / 2.0
            y = top_y - h
            c.drawImage(img_path, x, y, width=w, height=h,
                        mask='auto', preserveAspectRatio=True, anchor='n')
            logging.info(f"Logo dessiné: {img_path}")
            return
        except Exception as e:
            logging.warning(f"Erreur lors du chargement de l'image {img_path}: {e}")
    
    # Placeholder plus élégant
    w, h = max_w, max_h
    x = cx - w / 2.0
    y = top_y - h
    c.setStrokeColor(darkgrey)
    c.setLineWidth(2)
    c.rect(x, y, w, h, stroke=1, fill=0)
    c.setFont("Helvetica-Bold", 12)
    c.setFillColor(darkgrey)
    c.drawCentredString(cx, y + h/2 - 6, "LOGO")
    c.setFillColor(black)  # Reset color

def build_grouped(df):
    """
    Regroupe les données par catégorie avec validation robuste.
    
    Args:
        df (pandas.DataFrame): DataFrame source
        
    Returns:
        dict: Dictionnaire groupé par catégorie
        
    Raises:
        ValueError: Si les colonnes requises ne sont pas trouvées
    """
    # Mapping flexible des noms de colonnes
    cols_lower = {c: c.strip().lower() for c in df.columns}
    
    # Recherche des colonnes avec plus de flexibilité
    col_cat = next((c for c, v in cols_lower.items() 
                   if v in {"animal", "categorie", "catégorie", "cat", "category"}), None)
    col_prod = next((c for c, v in cols_lower.items() 
                    if v.startswith("produit") or v in {"item", "product", "nom"}), None)
    col_prixnum = next((c for c, v in cols_lower.items() 
                       if v in {"prix_num", "prixnum", "price_num", "prix_numerique"}), None)
    col_prix = next((c for c, v in cols_lower.items() 
                    if v.startswith("prix") or v.startswith("price")), None)
    col_actif = next((c for c, v in cols_lower.items() 
                     if v in {"actif", "active", "is_active", "enabled", "disponible"}), None)

    # Validation
    if not col_cat:
        raise ValueError(f"Colonne catégorie non trouvée. Colonnes: {list(df.columns)}")
    if not col_prod:
        raise ValueError(f"Colonne produit non trouvée. Colonnes: {list(df.columns)}")
    if not (col_prixnum or col_prix):
        raise ValueError(f"Colonne prix non trouvée. Colonnes: {list(df.columns)}")

    logging.info(f"Colonnes trouvées - Cat: {col_cat}, Prod: {col_prod}, Prix: {col_prix or col_prixnum}")
    
    # Filtre par statut actif si disponible
    original_count = len(df)
    if col_actif:
        df = df[df[col_actif].map(truthy)]
        logging.info(f"Filtrage actif: {len(df)}/{original_count} lignes conservées")
    
    # Construction du dictionnaire groupé
    grouped = {k: [] for k in CATEGORIES_ORDER}
    processed_count = 0
    
    for _, r in df.iterrows():
        cat = str(r[col_cat]).strip()
        if cat not in grouped:
            logging.warning(f"Catégorie inconnue ignorée: '{cat}'")
            continue
            
        name = str(r[col_prod]).strip()
        if not name or name.lower() in {"nan", "none"}:
            continue
            
        # Priorité au prix numérique
        if col_prixnum and pd.notna(r[col_prixnum]):
            price = format_price(r[col_prixnum])
        else:
            price = format_price(r[col_prix])
            
        grouped[cat].append((name, price))
        processed_count += 1
    
    # Tri alphabétique des produits
    for k in grouped:
        grouped[k] = sorted(grouped[k], key=lambda t: t[0].lower())
        if grouped[k]:
            logging.info(f"Catégorie {k}: {len(grouped[k])} produits")
    
    logging.info(f"Total: {processed_count} produits traités")
    return grouped

def draw_pdf(output_pdf, logo_file, grouped):
    page_w, page_h = landscape(A4)
    c = canvas.Canvas(output_pdf, pagesize=(page_w, page_h))
    c.setTitle(TITLE_TEXT)

    # Marges
    left_margin = 18 * mm
    right_margin = 18 * mm
    top_margin = 18 * mm
    bottom_margin = 16 * mm
    inner_w = page_w - left_margin - right_margin

    # Titre (maintenant en haut sans logo)
    center_x = page_w / 2.0
    title_y = page_h - top_margin - 10 * mm
    c.setFont("Helvetica-Bold", 20)
    c.drawCentredString(center_x, title_y, TITLE_TEXT)

    # Logo en bas à droite
    logo_max_h = 80 * mm
    logo_max_w = 160 * mm
    logo_x = page_w  - 45 * mm  # Décalé vers la gauche pour accommoder la taille
    logo_y = bottom_margin + 65 * mm  # Légèrement plus haut pour accommoder la taille
    draw_centered_image(c, logo_file, logo_x, logo_y, logo_max_w, logo_max_h)

    # Pied de page avec timestamp
    timestamp = datetime.now().strftime("%d.%m.%Y à %H:%M")
    footer_with_date = f"{FOOTER_TEXT}"
    c.setFont("Helvetica", 9)
    c.drawCentredString(center_x, bottom_margin - 6, footer_with_date)

    # Colonnes
    col_count = 4
    col_gap = 8 * mm
    col_w = (inner_w - (col_gap * (col_count - 1))) / col_count
    start_x = left_margin
    start_y = title_y - 15 * mm  # Plus d'espace après le titre

    header_font = ("Helvetica-Bold", 14)
    item_font = ("Helvetica", 11)
    price_font = ("Helvetica-Bold", 11)
    line_leading = 6.2 * mm
    header_spacing = 5.5 * mm  # Augmenté de 3.2mm à 5.5mm pour plus d'espace

    dot_char = "."
    dot_font = "Helvetica"
    dot_size = 11

    def draw_item_line(col_x, y, name_text, price_text):
        c.setFont(item_font[0], item_font[1])
        c.drawString(col_x, y, name_text)

        c.setFont(price_font[0], price_font[1])
        pw = stringWidth(price_text, price_font[0], price_font[1])
        px = col_x + col_w - pw
        c.drawString(px, y, price_text)

        nw = stringWidth(name_text, item_font[0], item_font[1])
        start_x_dots = col_x + nw + 4
        end_x_dots = px - 4
        if end_x_dots > start_x_dots:
            avail = end_x_dots - start_x_dots
            cw = stringWidth(dot_char, dot_font, dot_size)
            n = int(avail // cw)
            if n > 0:
                c.setFont(dot_font, dot_size)
                c.drawString(start_x_dots, y, dot_char * n)

    # Dessin par colonne
    x = start_x
    for cat in CATEGORIES_ORDER:
        c.setFont(header_font[0], header_font[1])
        c.drawString(x, start_y, cat)
        y = start_y - header_spacing
        for name, price in grouped.get(cat, []):
            if y < bottom_margin + 10 * mm:
                break  # garde sur une seule page
            draw_item_line(x, y, name, price)
            y -= line_leading
        x += col_w + col_gap

    c.showPage()
    c.save()

def get_incremented_filename(pdf_folder, base_filename):
    """
    Génère un nom de fichier incrémenté pour éviter les écrasements.
    
    Args:
        pdf_folder (str): Dossier de destination
        base_filename (str): Nom de fichier de base
        
    Returns:
        str: Chemin complet du fichier avec incrément si nécessaire
    """
    name, ext = os.path.splitext(base_filename)
    counter = 1
    output_path = os.path.join(pdf_folder, base_filename)
    
    while os.path.exists(output_path):
        timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        new_filename = f"{name}_{timestamp}{ext}"
        output_path = os.path.join(pdf_folder, new_filename)
        break  # Utilise timestamp au lieu d'incrément pour plus d'unicité
    
    return output_path

def validate_inputs(args):
    """
    Valide les arguments d'entrée.
    
    Args:
        args: Arguments parsed par argparse
        
    Raises:
        SystemExit: Si une validation échoue
    """
    if not os.path.exists(args.excel):
        logging.error(f"Fichier Excel non trouvé: {args.excel}")
        sys.exit(1)
        
    if args.logo and not os.path.exists(args.logo):
        logging.warning(f"Logo non trouvé: {args.logo} (un placeholder sera utilisé)")
    
    # Validation de l'extension
    if not args.excel.lower().endswith(('.xlsx', '.xls')):
        logging.warning(f"Extension de fichier inhabituelle: {args.excel}")

def main():
    """Point d'entrée principal avec gestion d'erreurs améliorée."""
    ap = argparse.ArgumentParser(
        description="Génère un PDF menu A4 paysage à partir d'un Excel",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Exemples d'utilisation:
  %(prog)s data.xlsx -l logo.png
  %(prog)s data.xlsx -l logo.png -o menu_special.pdf
  %(prog)s data.xlsx -l logo.png -s "Feuille2"
        """
    )
    ap.add_argument("excel", help="Chemin du fichier .xlsx/.xls")
    ap.add_argument("-s", "--sheet", default=SHEET_DEFAULT, 
                   help=f"Nom de la feuille (défaut: {SHEET_DEFAULT})")
    ap.add_argument("-l", "--logo", 
                   help="Chemin du logo PNG (optionnel, placeholder si absent)")
    ap.add_argument("-o", "--output", default="Liste_prix_viande_de_chasse.pdf", 
                   help="Nom du PDF de sortie")
    ap.add_argument("-v", "--verbose", action="store_true", 
                   help="Mode verbeux (plus de logs)")
    
    args = ap.parse_args()
    
    if args.verbose:
        logging.getLogger().setLevel(logging.DEBUG)
    
    try:
        # Validation des entrées
        validate_inputs(args)
        
        # Création du dossier PDF
        pdf_folder = "pdf"
        os.makedirs(pdf_folder, exist_ok=True)
        logging.info(f"Dossier PDF créé/vérifié: {pdf_folder}")
        
        # Génération du nom de fichier
        output_filename = os.path.basename(args.output)
        output_path = get_incremented_filename(pdf_folder, output_filename)
        
        # Lecture du fichier Excel
        logging.info(f"Lecture du fichier Excel: {args.excel}")
        try:
            df = pd.read_excel(args.excel, sheet_name=args.sheet)
            logging.info(f"Données lues: {len(df)} lignes, {len(df.columns)} colonnes")
        except Exception as e:
            logging.error(f"Erreur lecture Excel: {e}")
            sys.exit(1)
        
        # Traitement des données
        categories_order = extract_categories(df)
        grouped = build_grouped(df)
        
        # Génération du PDF
        logging.info(f"Génération du PDF: {output_path}")
        draw_pdf(output_path, args.logo, grouped)
        
        print(f"✅ PDF généré avec succès: {output_path}")
        
        # Statistiques finales
        total_items = sum(len(items) for items in grouped.values())
        print(f"📊 {total_items} produits répartis dans {len([k for k, v in grouped.items() if v])} catégories")
        
    except KeyboardInterrupt:
        logging.info("Interruption par l'utilisateur")
        sys.exit(130)
    except Exception as e:
        logging.error(f"Erreur inattendue: {e}")
        if args.verbose:
            import traceback
            traceback.print_exc()
        sys.exit(1)


if __name__ == "__main__":
    main()

