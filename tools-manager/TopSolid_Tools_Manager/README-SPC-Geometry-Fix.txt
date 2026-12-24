Correctif cumulatif pour TopSolid Tools Manager 9.19.100
Installer sur FULL_CLEAN_STARTUP_FIX + Dossier_Reliability_Patch.
Remplace seulement le lecteur de cotes, le convertisseur, l'exporteur et le module UI, plus intégration du dossier.
- Ajout u8/U8 ISO 286-2:2010 avec sous-intervalles 0 < nominal <=500 mm, H7/h6/g6 conservés.
- Page et Zone visibles; pas d'inférence de zone sans donnée native. Zone conservée dans CSV et commentaire CAP si disponible.
- Hauteurs de chanfreins clairs, séparation des angles pour un composé sans tolérance particulière. Correction manuelle edge-iso/angle-iso. Les angles restent en CSV, pas de CAP en degrés sans preuve native.
- Lecture des entités ChamferDimensionEntity si l'API expose des données, sinon diagnostic et ligne non résolue. Pas de modification des documents TopSolid.
- Propositions ISO 2768-1:1989 uniquement à confirmer sur le plan. Si le plan exige une autre édition, utiliser les valeurs vérifiées.
- Contrôler toutes les données d'inspection sur le plan et tester sur base SPC isolée. Windows/TopSolid non exécutés ici.
- Tests : Test-DraftingExtended.py et régression des tests existants.
