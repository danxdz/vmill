TOPSOLID TOOLS MANAGER 9.19.100 — Contrôle cotes / Inspection editor
Fonctionnalités déjà intégrées dans le FULL CLEAN avec correction du démarrage.
Extraire le ZIP complet dans un nouveau dossier. Runtime CAD et moteur SPC inchangés.
Le correctif inclut les changements ISO/CAP/filtres du correctif précédent.

UTILISATION
1. Ouvrir Contrôle cotes, lire le plan ou importer le CSV TopSolid.
2. ISO m est présélectionné. Pour les cotes natives dont les tolérances ne sont pas lues,
   sélectionner les cotes (Tout sélectionner visible), puis Confirmer ISO (sélection).
   Confirmer uniquement après lecture de la prescription générale du plan et vérification
   que chaque cote n'a pas de tolérance individuelle. Les cotes non admissibles restent bloquées.
3. Corriger cote / ajustement : une ligne à la fois. Saisir nominal, type, limites ou H7/h6/g6,
   et commentaire de contrôle. Confirmer sur le plan original. Les valeurs d'origine restent
   dans les preuves et la correction reste locale. Aucun changement TopSolid.
4. Les corrections sont sauvegardées dans Inspection\Corrections.json, par empreinte de la
   cote et de sa source/révision. Si les données natives changent, l'ancienne correction
   n'est pas réappliquée. Les corrections confirmées ISO conservent leur classe ; pour les
   changer ou les retirer, Annuler corrections (sélection), puis confirmer la nouvelle classe.
   La sélection est conservée lors d'un rafraîchissement du même audit dans la session.
   La sélection n'est pas persistée après fermeture de l'application.
5. Aperçu SPC sélection : choisir le PN, vérifier le plan, ouvre un rapport texte avec LIT,
   LST, cible, LIC, LSC, LIA et LSA généré par le moteur CAP existant. Aucun CAP n'est écrit.
6. CAP toutes les cotes ou CAP SPC sélection. Les exclusions sont annoncées. Export de
   sélection bloqué si une cote est invalide. Confirmation des propositions ISO requise.
   Le programme vérifie les empreintes des valeurs affichées avant écriture du CAP.

LIMITES
- ISO 2768-1:1989 tables des dimensions linéaires ordinaires m/f. Pas de tolérance générale
  déduite pour les rayons, les angles, les exigences inconnues, ou les valeurs hors domaine.
- ISO 286-2 : H7, h6, g6 pour diamètres explicites >0 et <=500 mm, bornes en micromètres.
  Autres classes et ajustements composés non pris en charge automatiquement. Vérification
  sur le plan et la norme applicable obligatoire. Sources de recoupement :
  https://cncvia.com/en/tools/fits/
  https://www.sizemarker.com/tools/iso-286-tolerance-chart
- Le nominal API (m -> mm pour Length/mm) est indicatif, affiché séparément. Si différent
  du nominal affiché, le CAP est bloqué jusqu'à correction manuelle vérifiée.
- Les noms et valeurs de propriétés pertinentes publiés par IElements sont conservés dans
  le nouvel audit property_evidence (diagnostic seulement). Ne permettent pas encore de
  certifier la récupération complète des tolérances natives. Ne pas remplacer une tolérance
  individuelle manquante par une ISO générale sans contrôle du plan.
- Le rapport HTML ne classe pas OK/NOK sur les limites calculées/éditées, par prudence.
- Mesures et affectation automatique aux opérations : non implémentées.
- Import CAP uniquement sur base SPC de test jusqu'à validation native.

VALIDATION
Python : 33 tests unitaires/régression OK (5 CSV, 8 éditeur, 6 ISO, 6 natif, 8 export).
Audit utilisateur PEIGNE : 6 cotes, 6 propositions ISO m confirmées en simulation ; CAP
synthétique PTEST_FICTIF : 6 x 77 champs, 0 erreur, 0 avertissement.
CSV précédent : 19 entrées et 13 caractéristiques admissibles après proposition ISO m.
Windows PowerShell/WinForms, nouveaux getters de propriétés et SPC natif : non exécutés ici.
Exécuter Run-Source-Check.cmd sur Windows puis relire un plan et tester sur base isolée.
