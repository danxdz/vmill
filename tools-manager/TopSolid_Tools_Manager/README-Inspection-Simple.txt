TopSolid Tools Manager 9.19.100 - Contrôle cotes simplifié
Prérequis : FULL_CLEAN_STARTUP_FIX (16 décembre 2026).
Fermer l’application. Extraire ce ZIP à la racine du dossier TopSolid_Tools_Manager, remplacer les fichiers listés.
Lire le plan ou importer CSV/audit. ISO 2768 classe m par défaut ; f ou Off disponibles.
Les propositions ISO s’affichent directement pour les cotes admissibles. Les cotes natives doivent avoir une valeur affichée cohérente avec la valeur API et aucune annotation particulière reconnue. Cela ne prouve pas l’absence de tolérance individuelle. Confirmer sur le plan avant export CAP. Les angles, rayons ambigus, ajustements non pris en charge et conflits de nominal restent à vérifier.
Toutes les cotes est le périmètre par défaut ; Sélection utilise les lignes visibles sélectionnées (Ctrl+A, Ctrl/Maj). Clic droit en-tête : filtres. Double-clic ligne : correction. Plus : outils secondaires et colonnes détaillées.
CAP : PN puis une confirmation globale (classe, limites, exclusions). Le CAP de sélection bloque si une cote est inadmissible. Export toutes : exclusions annoncées, jamais silencieuses.
Les anciennes confirmations ISO par ligne restent sur disque mais le sélecteur global les remplace ; les corrections manuelles et ajustements sauvegardés restent prioritaires. Off désactive les propositions générales.
Tests Python : 34/34. Audit PEIGNE et CSV original testés en mode isolé. Validation Windows PowerShell, WinForms, extraction native complète et import SPC réel non exécutés ici. Import SPC sur base de test uniquement.
