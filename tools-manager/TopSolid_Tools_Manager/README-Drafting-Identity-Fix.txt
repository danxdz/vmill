TopSolid Tools Manager 9.19.100 - correctif DocumentId / selection de plan
Prerequis : patch Drafting Selection deja installe (Contrôle cotes avec selection).
Fermer Tools Manager (TopSolid peut rester ouvert). Extraire dans le dossier contenant
TopSolid-Tools-Manager.ps1, en remplacant les fichiers. Aucun runtime ni HTML remplace.
Dans PowerShell, depuis le dossier application :
  powershell.exe -NoProfile -File .\Tests\Test-DraftingSelection.ps1
Puis relancer Tools Manager > Contrôle cotes > Lire les cotations du plan.
Le plan unique est choisi automatiquement ; sinon choisir le plan dans la liste.
Le document selectionne est revalide par egalite native, sans DocumentId.Id.
Ne pas enregistrer ou fermer de plan automatiquement. Un plan sans identifiant PDM est refuse.
En cas d'erreur, envoyer le nouveau Drafting-dimensions.json (champ failure avec ligne et pile).
Validation : source comparee au patch precedent et aux usages existants du projet ;
archive verifiee. Tests PowerShell fournis mais non executes ici (Windows/TopSolid indisponibles).
