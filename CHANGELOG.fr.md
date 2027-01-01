# Historique

## [0.6.0] - 2027-01-01

- Réduction des fausses ombres sur les murs derrière les objets suspendus avec l’occlusion par horizons en HDR MSAA.
- Réduction des variations d’ombre le long des nervures fines en mouvement de caméra avec l’occlusion par horizons en HDR MSAA.
- Ajustement de la tolérance de profondeur selon l’angle de vue pour préserver les ombres de contact au sol.
- Réduction du scintillement des ombres de contact sur les arêtes fines grâce au MSAA de la géométrie utilisée par l’occlusion par horizons en HDR.
- Stabilisation des contacts à l’arrêt avec les rayons temporels grâce à quatre orientations d’occlusion par horizons.
- Correction d’un saut d’éclairage dans le shader PBR spécialisé avec une sonde locale et des rayons solaires à demi-résolution.
- Meilleure conservation de l’occlusion ambiante sur les surfaces inclinées lors de la reconstruction à pleine résolution.

- Réduction du scintillement des chanfreins et des contacts au sol par pondération des échantillons d’horizon et réutilisation de l’occlusion ambiante avec les rayons solaires temporels.

- Réduction du scintillement des traits fins et des ombres de contact lorsque la netteté HDR est active.

- Réduction du scintillement de l’occlusion par horizons en mouvement grâce à un échantillonnage adapté au filtre bilatéral.

- Correction des marches dans les pénombres solaires et réduction des hachures de l’occlusion ambiante par horizons.

- Fusion du filtre d’occlusion ambiante avec les rayons à demi-résolution et réutilisation des normales, de la profondeur et de l’occlusion brute à entrées constantes.

- Cumul des pixels des cibles écran et HDR dans `PassTiming.total_pixels`.

- Spécialisation du Forward pour les sondes locales avec un seul soleil, des rayons à demi-résolution et une texture ORM commune.

- Ajout de `Mesh.spatially_grouped()` pour les maillages statiques et de `OcclusionCulling.merge_gap_triangles` pour réduire les appels de dessin.

- Ajout de `OcclusionCulling` pour filtrer les plages de triangles hors champ ou occultées par des volumes opaques déclarés.

- Ajout de l’option `limit_render_ahead` pour limiter l’avance du CPU sur le GPU pendant le rendu HDR avec cartes écran.

- Le Forward générique et les captures de sondes partagent une seule lecture anisotrope pour les canaux ORM lorsque l’image et la transformation UV coïncident.

- Réutilisation de l’inverse de W fourni par la rastérisation pour l’occlusion et les rayons du Forward. Une composante interpolée en moins, avec conservation du cadrage hors écran et de la couverture MSAA.

- Reconstruction des rayons guidée par la profondeur avant la boucle des lumières du Forward et lecture unique de l’historique par pixel à matrice de vue-projection identique.

- Optimisation du filtrage PCSS des ombres projetées avec coordonnées partagées et accès direct pour les projections occupant tout l’atlas.

- Profilage optionnel des passes par synchronisation GPU et optimisation des lumières ponctuelles, du grain, des rayons et de l’occlusion par horizons.

- Spécialisation optionnelle du rendu PBR Forward pour les surfaces opaques texturées avec carte écran ou sonde locale.

- Reprojection des rayons solaires avec contrôle de profondeur par voisin et plafond optionnel `Skybox.sun_ray_temporal_steps`.

- Ajout de la reconstruction temporelle HDR, de la résolution adaptative, du préfiltrage GGX et des reflets en espace écran en option.

- Ajout de l’éclairage diffus directionnel précalculé, de l’occlusion par horizons et de la reprojection temporelle des rayons à demi-résolution.

- Ajout de la prépasse de profondeur optionnelle `Scene3D.Plugin(depth_prepass:true)` pour le rendu Forward opaque.

- Calcul optionnel des rayons solaires à demi-résolution avec reconstruction guidée par la profondeur via `Skybox.sun_ray_half_resolution`.

- Réglage du nombre maximal d’échantillons par rayon solaire avec `Skybox.sun_ray_max_steps` en mode à pas spatial. La valeur par défaut reste 64.

- Rebond diffus sur un sol horizontal en fonction des ombres du soleil et de l’occlusion ambiante.

- Ajout d’un pas en unités de monde et d’une diffusion anisotrope pour les rayons solaires à travers les ouvertures.

- Ajout de `ReflectionProbe` pour les reflets locaux sur les matériaux opaques éclairés, avec projection sur boîte et capture HDR en cache.

- Correction des triangles sombres aux raccords des ombres ponctuelles sur les marches.

- Le rendu évite les calculs de ciel derrière les surfaces opaques et adapte le filtrage des ombres et la diffusion solaire. La composition du halo utilise une lecture bilinéaire par niveau. Le ciel réutilise une table de bruit volumétrique et les matériaux ignorent les textures absentes.

- Le cache d’ombres met à jour les seules faces dont la projection change lorsque les objets et la disposition de l’atlas restent stables. La scène HDR accepte une hauteur maximale et un MSAA indépendants de la sortie.

- Le ciel procédural calcule la diffusion solaire dans une couche de cumulus et anime les filaments proches à une vitesse distincte.

- Ajout de la composition HDR optionnelle avec halo et étalonnage, du relief de surface, des trouées dans les ombres du feuillage, du vent sur les normales et du rebond diffus près du sol.

- La diffusion solaire optionnelle tient compte des obstacles entre le soleil et les points traversés par le regard.

- Les matériaux acceptent des variations de couleur en coordonnées monde et une transmission diffuse pour le feuillage.

- Ajout du ciel d’après-midi, de nuages animables et de brume sur les surfaces éclairées.

- Les petites lumières ponctuelles partagent plus efficacement l’atlas avec un soleil fixe. L’option `cache_shadows` du plugin permet de réutiliser les ombres inchangées.

- Les pipelines de la caméra et du SSAO utilisent désormais le format de profondeur choisi dans GFX.Rendering.

- Ajout de la vue isolée `AmbientOcclusion3D.visualize`. Le SSAO utilise les normales des triangles et un filtre qui tient compte de la profondeur pour limiter les bandes dans les angles.

- Ajout de l’occlusion ambiante en espace écran, activable à chaud avec la ressource `AmbientOcclusion3D`. Elle est désactivée par défaut.

- Le rendu des ombres ponctuelles élimine les lots hors de chaque face, y compris les groupes spatiaux. Le shader limite les calculs aux lampes à portée et sépare les surfaces opaques des masques alpha. Les statistiques de soumission peuvent donc changer.

## [0.5.0] - 2026-12-27

- Une instance de modèle peut libérer les entités et assets créés par son instanciation.

- Le filtrage des ombres solaires tient compte de la pente des surfaces. Une douceur solaire élevée élargit aussi le filtre près des contacts, où les bords dentelés étaient les plus visibles.

## [0.4.0] - 2026-11-09

- Recalcule les bornes de visibilité des lots quand le rayon du maillage change, même à transformation inchangée ; les géométries déformables restent visibles pendant leur déplacement.

- `Geometry.Cylinder.make` crée un cylindre fermé configurable : normales radiales, bouchons séparés, couture UV et validation des dimensions/résolution.

- Adopte la déclaration `Result` unique : l’appel ordinaire rend la valeur
  ou arrête le programme sur erreur ; `try appel()` conserve le `Result`. Les
  anciens appels stockant un résultat et propagations deviennent explicites.
  Cette version requiert Silex 0.48.0 ou supérieur et les versions coordonnées
  de ses dépendances.

- Conserver les clips Canvas dans `CanvasPanel` et refuser explicitement leur conversion en meshes avec `Meshes.add_canvas_geometry`.

- Les meshes vectoriels issus de lignes Canvas avec police de secours conservent des caches de contours distincts par face.

- `ViewportAxisController3D` installe automatiquement son widget et sa caméra, avec leurs dépendances graphiques. Les réglages explicites et une caméra première personne déjà demandée sont conservés.
