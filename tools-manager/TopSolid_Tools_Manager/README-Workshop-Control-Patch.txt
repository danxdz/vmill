TopSolid Tools Manager 9.19.100 — Contrôle cotes + vues atelier + STEP
PATCH INCRÉMENTAL uniquement. Extraire à la racine de l'application existante
9.19.100 avec les correctifs Auto ISO et Drafting DocumentId déjà installés.
Fermer Tools Manager avant extraction. Run-Source-Check.cmd puis redémarrer.

Contrôle cotes : CSV toutes les cotes, CSV sélection, CAP SPC sélection.
Sélection de lignes Ctrl/Maj. CSV UTF-8 BOM, séparateur point-virgule,
décimales françaises. CAP 7.8.2.4 via le script SPC V10.3 fourni, inchangé.
Le PN doit être confirmé. Le CAP contient seulement la sélection; le lot entier
est bloqué si une cote manque de tolérances explicites, n'est pas en mm, ou si
les limites/77 champs sont incohérents. Vérifier les valeurs sur le plan;
import SPC en base de test avant usage réel. Aucune écriture directe dans SPC.

Gamme Config : deux miniatures compactes (station et ISO) par outil de coupe.
Les dimensions et points pilotés restent dans la fiche détaillée; la cote de
sortie est dessinée uniquement si les ancrages natifs sont vérifiés.
Pour les anciens dossiers, régénérer le HTML; modèle par défaut pour appliquer
la fiche détaillée aux vues personnalisées existantes (avec confirmation).
Le bloc réel n'est affiché en station que si une association native ou une
association documentaire unique avec le repère source est disponible.
Les associations géométriques candidates restent à vérifier; sinon la miniature
indique « Bloc non résolu ». Aucun cube fictif, aucune position P1/P2 déduite.

Conversion STEP : délais par requête OCCT (60 s), récupération couleur limitée
à 4 lectures / 20 s après le maillage, bouton Ignorer cet aperçu STEP. La
conversion passe à l'élément suivant après échec/annulation. Si la récupération
couleur est interrompue, la géométrie principale est conservée. Les maillages
partiellement récupérés ne sont pas ajoutés au cache de couleurs. Les STEP
source et le runtime CAO sont inchangés.

Tests hors ligne : 28 suites JS PASS (dont fixtures OCCT WASM existantes),
8 tests Python de sélection/export PASS, self-test SPC PASS. Syntaxe JS OK.
Windows PowerShell/WinForms, export TopSolid réel, premiers outils et import
natif SPC restent à vérifier. Aucun déploiement, aucune modification PDM.
