# GFX.Scene3D

`GFX.Scene3D` possède les données de scène 3D et les outils qui agissent
réellement sur ce domaine : matériaux, lumières, ombres, sélection et gizmos de
transform. Ces concepts n’appartiennent ni à `GFX.Rendering`, ni à un domaine
éditeur séparé.

Le démonstrateur exécutable
`Silex-Examples/Sources/VectorFontShowcase/Main.sx` fournit les quatre petites
fonctions `required_*` qui rendent la politique d’erreur de l’application
explicite ; le cœur de son usage est :

```silex
use GFX.Scene3D.Material as Material3D
use GFX.Scene3D.Rotator as Rotator3D
use GFX.Scene3D.Transform as Transform3D
```

Les shaders de maillage, grille, sprite, lumière, ombre, sélection et outline
appartiennent au package. Sans lumière explicite, le renderer fournit un
éclairage studio neutre relatif à la caméra. Ajouter une lumière désactive ce
repli.

## Axe de viewport

`ViewportAxis` affiche les six directions du monde dans le coin supérieur
droit. Son controller séparé gère survol, vues prédéfinies et orbite.

Le catalogue aplati conserve les suffixes dimensionnels :

```silex
use GFX.Plugins

application
    ..add_plugin(Plugins.ViewportAxisController3D())
```

`ViewportAxisController3D` installe le widget d’axes, une caméra de viewport
et les scènes 2D/3D nécessaires. Ajoutez explicitement `ViewportAxis3D`,
`ViewportCamera3D` ou `Window` pour personnaliser leurs réglages, dans l’ordre
de votre choix avant `run()`. Une caméra `FirstPersonCamera3D` explicite est
conservée sans ajout d’une seconde caméra de viewport.

`Plugins.Scene3D` installe ECS et Rendering, possède le cache de meshes et
enregistre une passe 3D avec profondeur. Un renderer alternatif peut consommer
les mêmes composants sans ce plugin.

```silex
application.add_plugin(Plugins.Scene3D())
```

Avec `Plugins.BundleManager`, ce Plugin peut rester global afin que les
catalogues, pipelines et lots survivent aux transitions. Il étend
automatiquement les Bundles avec le même `Plugins.Scene3D` ; les systèmes de
préparation consultent alors leur `World` local. `Plugins.Scene2D` suit la même
règle et les deux domaines peuvent préparer le contenu d’un même Bundle.

```silex
application
    ..add_plugin(Plugins.Scene2D())
    ..add_plugin(Plugins.Scene3D())
    ..add_plugin(Plugins.BundleManager(bundle))
```

Un Bundle autonome peut installer `Plugins.Scene3D()` lui-même afin de posséder
sa fenêtre et sa pile de rendu.

## Matériaux PBR

`Material` décrit les propriétés scalaires. `MaterialSettings` porte textures
et état raster, et `MaterialTextures` regroupe les images sans devenir un
composant supplémentaire.

```silex
use GFX.Assets.Image
use GFX.Color
use GFX.ECS
use GFX.Scene3D

let albedo = images.add(Image.solid(Color.white()))
world.spawn(ECS.EntityRecipe()
    ..with(Scene3D.Transform())
    ..with(Scene3D.Mesh(mesh))
    ..with(Scene3D.Material(
        metallic:0.2,
        roughness:0.6
    ))
    ..with(Scene3D.MaterialSettings(
        textures:Scene3D.MaterialTextures(
            albedo:Scene3D.MaterialTexture(image:albedo)
        ),
        alpha:Scene3D.AlphaMode.blend,
        double_sided:true
    ))
)
```

Le renderer gère textures de couleur, normale, metallic-roughness, occlusion et
émission. Les surfaces blend sont triées loin-vers-près sans écriture de
profondeur. Le sampler par défaut répète, filtre linéairement, génère les
mipmaps et utilise l’anisotropie.

## Sondes de réflexion locales

Partagez une même sonde entre les matériaux opaques éclairés d’une pièce.
Placez le point de capture dans un espace dégagé, strictement à l’intérieur
des limites de la pièce en coordonnées monde. La résolution par face doit
être une puissance de deux de 16 à 1024 (256 par défaut).

```silex
var room = Scene3D.ReflectionProbe(
    position:Math.Vec3(0.0,7.0,0.0),
    minimum:Math.Vec3(-30.0,-0.5,-40.0),
    maximum:Math.Vec3(30.0,14.0,40.0),
    resolution:512)
var settings = Scene3D.MaterialSettings(reflection_probe:room)
```

Le moteur capture six vues HDR au premier usage. Elles contiennent les
maillages opaques et masqués, les ombres disponibles et le ciel visible.
Les surfaces translucides, les panneaux Canvas et les réflexions récursives
sont exclus. Appelez `room.invalidate()` après une modification du décor
ou de la lumière. Déplacer la caméra ou régler `room.intensity` (1 par
défaut) ne nécessite aucune nouvelle capture.

La projection sur la boîte corrige la parallaxe de la pièce. Les objets
intérieurs restent approximatifs. La rugosité sélectionne le niveau de mipmap.
Hors de la boîte ou sans prise en charge des cubemaps HDR en cible de rendu,
le matériau conserve son environnement habituel. Une sonde de 512 pixels
occupe environ 16 Mio par moteur de rendu, mipmaps comprises.

## Sprites et billboards

`Sprite` rend une image sur un quad 3D sans passer par un mesh ou un matériau
PBR. `Billboard.none` suit la rotation du `Transform`, `face_camera` fait face
à la caméra complète et `face_camera_y` conserve l’axe vertical du monde.

```silex
let image = images.add(Image.solid(Color.white()))
world.spawn(ECS.EntityRecipe()
    ..with(Scene3D.Transform(position:Math.Vec3(0.0, 1.0, 0.0)))
    ..with(Scene3D.Sprite(
        image:image,
        size:Math.Vec2(2.0),
        billboard:Scene3D.Billboard.face_camera
    ))
)
```

Les sprites et les meshes transparents partagent un tri loin-vers-près. Les
sprites adjacents qui utilisent la même image et le même sampler sont envoyés
en un draw instancié, même si leurs modes de billboard diffèrent. Le pipeline
teste la profondeur des surfaces opaques mais n’écrit pas dans le depth
buffer. `region(...)`, `sampling(...)`, `pivot`, `size` et `color` restent des
propriétés propres à chaque instance.

## Modèles importés

`GFX.Assets.Model` reste une valeur décodée portable. `Scene3D.instantiate` est
le pont explicite vers les meshes, images et entités de scène.

```silex
use GFX.Assets.GLTF
use GFX.Scene3D

let model = GLTF.load("Assets/Models/Robot.glb")
let instance = Scene3D.instantiate(model, world, meshes, images)
print("$(instance.entities.count()) primitives")
```

Appelez `instance.remove(world, meshes, images)` avec le monde et les magasins
d’origine pour retirer les entités et libérer les assets créés pour cette
instance.

La géométrie procédurale reste indépendante et produit des
`Scene3D.Geometry.Mesh` natifs.

## Texte vectoriel planaire

`Scene3D.Text` convertit un `GFX.Font.GlyphRun` façonné en triangles physiques.
Le plan fournit une origine et deux axes 3D non nuls et non colinéaires. L’axe
Y-up de la fonte est conservé, la normale est le produit vectoriel normalisé
des axes, et le mesh obtenu emprunte ensuite exactement le chemin ordinaire de
`Mesh`, `Material`, des lumières et des shadow maps.

```silex
use GFX.Font
use GFX.Scene3D
use STD.Math

var face = required_face(Font.Face.default())
var instance = required_instance(Font.Instance.create(face, size:1.0))
var run = required_run(instance.shape("Silex"))
let source = Scene3D.Text(
    run,
    plane:Scene3D.TextPlane(
        origin:Math.Vec3(0.0, 1.0, 0.0),
        x_axis:Math.Vec3(0.01, 0.0, 0.0),
        y_axis:Math.Vec3(0.0, 0.01, 0.0)
    )
)
let handle = required_text(meshes.add_text(source))
world.spawn(ECS.EntityRecipe()
    ..with(Scene3D.Transform())
    ..with(Scene3D.Mesh(handle, casts_shadows:true))
    ..with(Scene3D.Material(roughness:0.7))
    ..with(Scene3D.MaterialSettings(double_sided:true))
)
```

`Meshes` possède un cache borné de 1 024 tessellations, indexé par face,
variations, synthèse, glyphe et tolérance, mais pas par taille, couleur,
placement, caméra ou lumière. Deux textes de tailles différentes partagent
donc les mêmes triangles normalisés. `text_cache_stats()` rend les hits,
tessellations et placements observables pour les tests et profils.

`add_canvas_text` accepte aussi un `Canvas.TextLayer` vector-compatible,
préserve sa position et sa couleur, puis applique explicitement son repère
Y-down. Un glyphe bitmap/couleur sans contour échoue avant la frame avec un
`TextError` indiquant la face, le glyphe et son cluster. `text_bounds(handle)`
retourne les bornes physiques du mesh.

Le texte reste une surface sans épaisseur : `double_sided` est recommandé
quand il doit être visible ou projeter son ombre depuis les deux côtés. Le même
état de face est appliqué aux passes de couleur, aux ombres directionnelles et
aux ombres ponctuelles. `casts_shadows:false` retire le mesh de la passe
d’ombre. Les modes `opaque` et `mask` existants fonctionnent sans texture alpha,
puisque la silhouette et ses trous sont déjà décrits par les triangles.
Extrusion, bevel et parois latérales ne font pas partie de cette version.

## Panneaux Canvas et géométrie planaire

`CanvasPanel` conserve un Canvas sur une surface rectangulaire Scene3D. Le
frame logique, la densité fixe et la taille monde sont indépendants ; la
texture mesure exactement `ceil(frame * density)`. Le service public
`CanvasPanels` expose séparément mises à jour de surface, hits de cache et
passes d’ombre. Déplacer le panneau ou une lumière ne rerastérise pas le
Canvas ; modifier le dessin ne rafraîchit que sa surface.

```silex
world.spawn(ECS.EntityRecipe()
    ..with(Scene3D.Transform(position:Math.Vec3(0.0, 1.0, 0.0)))
    ..with(Scene3D.CanvasPanel(
        drawing,
        Canvas.Rect(Math.Vec2(), Math.Vec2(320.0, 180.0)),
        1.5,
        Math.Vec2(3.2, 1.8)
    ))
    ..with(Scene3D.CanvasPanelMaterial(
        alpha:Scene3D.AlphaMode.mask,
        alpha_cutoff:0.2
    ))
)
```

Le matériau dédié échantillonne la surface linéaire prémultipliée, la remet en
alpha droit pour l’éclairage, puis prémultiplie la sortie blend. Les modes
`opaque`, `mask`, `blend` et `unlit` sont explicites. Une ombre alpha-mask
échantillonne la couverture du Canvas ; elle ne projette pas le rectangle
plein. Une surface blend conserve les limites de tri des transparences 3D.

`Meshes.add_canvas_geometry` exprime l’autre intention. Il convertit les formes
vectorielles, gradients linéaires et textes à contours vers des positions,
normales et UV physiques selon un `PlaneMapping`. Les cercles et rectangles
arrondis sont réellement tessellés, donc leurs ombres respectent la
silhouette. Clips de groupe, ImagePaint, effets raster, frame dégénéré et axes
colinéaires sont refusés explicitement ; utiliser `CanvasPanel` pour ces cas. La conversion ne
crée ni extrusion ni bevel. `CanvasPanel` conserve le découpage rectangulaire
et les effets des couches via le compositeur de surfaces Scene2D.

## Ombres fixes et lumières ponctuelles

Lorsqu’un seul soleil fixe partage l’atlas avec des lumières ponctuelles,
le moteur dimensionne leurs six faces selon la plus grande portée et la
largeur de la zone solaire. Il les range sous la carte du soleil si cette
disposition lui donne plus de pixels que la grille uniforme.

Le moteur mélange les faces voisines uniquement dans le champ commun
des projections à 91°. Près du bord, le rayon du filtre diminue pour
que les lectures bilinéaires restent dans la tuile. Une contremarche
située au-delà du point éclairé ne masque donc plus ce point au raccord.

Pour une ombre ponctuelle douce, le moteur sonde le centre et la périphérie
du filtre. Si les cinq comparaisons indiquent une zone entièrement éclairée
ou entièrement masquée, il s’arrête. Sinon, il complète les seize lectures.
Pour le soleil, si les huit sondes et le centre sont dans l’ombre, le moteur
saute le filtre quand son rayon reste dans la zone sondée. Ces approximations peuvent
atténuer les détails plus fins que l’espacement des sondes.

Avec `Scene3D.Plugin(cache_shadows:true)`, le déplacement d’une lumière
ponctuelle entraîne uniquement le nettoyage et le dessin de ses six faces
si la disposition de l’atlas et les objets projetant des ombres restent
stables. Les compteurs incluent un triangle de nettoyage par face mise
à jour et restent à zéro quand tout l’atlas est réutilisé. Un changement
de géométrie ou de transformation d’un objet projetant des ombres impose
un recalcul complet. Les cascades liées à la caméra et les panneaux Canvas
projetant des ombres empêchent la réutilisation. Le cache est désactivé
par défaut.

## Ombres solaires ajustées à la caméra

Un `SunLight` avec `shadow_follows_camera` répartit l’atlas sur quatre cascades
stabilisées ajustées au frustum. `shadow_distance` fixe la frontière de qualité.
Des distances strictement croissantes peuvent remplacer la distribution
automatique.

```silex
var sun = Scene3D.SunLight()
sun.shadow_distance = 45.0
sun.shadow_cascade_distances = Math.Vec4(22.0, 31.0, 38.0, 45.0)
```

Le renderer choisit D32, puis D24 ou D16. Les ombres utilisent biais de
profondeur, PCSS et transition chevauchée entre cascades. Le back-face culling
reste actif pour un matériau simple-face et est désactivé par `double_sided`, y
compris dans les shadow maps. Une douceur nulle sélectionne une comparaison
bilinéaire unique. Pour une ombre solaire douce, le filtre conserve ses
16 comparaisons même si les huit sondes de recherche donnent toutes le
même résultat. Cela évite les marches visibles sur les murs proches.

## Batching automatique

Les entités opaques et alpha-mask compatibles sont automatiquement instanciées.
Les buffers persistants servent aux passes forward et shadow. Les chunks sont
rejetés contre frustums et distance de détail ; les surfaces blend restent des
draws séparés pour conserver leur ordre.

```silex
world.spawn(ECS.EntityRecipe()
    ..with(Scene3D.Transform())
    ..with(Scene3D.Instances(grass_transforms))
    ..with(Scene3D.Mesh(
        grass_mesh,
        shadow_distance:20.0,
        shadow_cascades:1
    ))
    ..with(grass_material)
)
```

`Instances` évite des milliers d’entités ECS équivalentes et rafraîchit ses
buffers quand `replace`, `append` ou `clear` change sa révision.

## Dispersion procédurale

`Scatter` produit des `Transform` déterministes à partir d’une seed, dans une
boîte ou un cercle, avec exclusions et variations de position, rotation et
échelle.

```silex
var rocks = Scene3D.Scatter(
    count:200,
    area:Scene3D.ScatterArea.box(Math.Vec2(80.0)),
    seed:42
)
rocks.exclude(Scene3D.ScatterArea.circle(5.0))
rocks.vary_rotation(Math.Vec3(), Math.Vec3(0.2, Math.two_pi(), 0.2))
rocks.vary_scale(Math.Vec3(0.3), Math.Vec3(1.8))
rocks.soften_edges(0.2)

for transform in rocks.generate() {
    world.spawn(ECS.EntityRecipe()
        ..with(transform)
        ..with(Scene3D.Mesh(rock_mesh))
        ..with(rock_material)
    )
}
```

Une exclusion impossible peut produire moins de transforms après un nombre
borné d’essais. Les placements restent indépendants d’ECS et des assets.

## Précision de la profondeur

Scene3D reprend le format de profondeur configuré dans `Rendering.Plugin.Settings`
pour le rendu de la caméra et le test de profondeur du SSAO. Pour les grandes
scènes, `depth_format:GPU.TextureFormat.depth32_float` réduit les conflits entre
surfaces lointaines. Les cartes d’ombres gardent leur propre format.

## Occlusion ambiante

Le plugin installe la ressource `Resources.AmbientOcclusion3D` (également
`Scene3D.AmbientOcclusion`). Elle est désactivée par défaut. Pour l’activer,
ajoutez `..add_resource(Resources.AmbientOcclusion3D(enabled:true))` à
l’application ou modifiez `enabled` dans un système de mise à jour.

Le rayon `radius` vaut 0,85 unité du monde et `strength` vaut 1 par défaut.
Avec `enabled:true`, activez `visualize` pour afficher uniquement la carte
filtrée en niveaux de gris. Le blanc indique une absence d’occlusion.
Une intensité nulle produit une carte blanche dans cette vue et désactive
le calcul en rendu normal. Un rayon nul désactive les deux modes.

Trois passes à demi-résolution sur chaque axe enregistrent les normales
géométriques et la profondeur des maillages opaques, estiment l’occlusion
avec 12 échantillons par pixel puis la filtrent selon la profondeur sur
un voisinage de 3 × 3 pixels. Les textures sont réutilisées entre les images.
Ces passes augmentent les compteurs de dessins et de triangles.

L’effet module la lumière ambiante et celle de l’environnement en complément
de la texture d’occlusion du matériau. Les lumières directes, l’émission et
le ciel restent inchangés. Les surfaces transparentes ou découpées par masque
alpha ne participent pas au calcul. Les objets hors champ et les surfaces
cachées ne peuvent pas occulter leurs voisins dans cette technique en espace
écran (SSAO).

## Tone mapping

Le tone mapping appartient au shading de Scene3D. Le shader fournit Reinhard,
ACES, Khronos PBR Neutral, Filmic et AgX ; Filmic et AgX utilisent les LUT
RGBA16F distribuées.

```silex
use GFX.Scene3D.ToneMapping as ToneMapping3D
use GFX.Scene3D.ToneMapping.Tables

let settings = ToneMapping3D.agx(exposure:0.5)
let tables = Tables.bundled()
```

`Tables` est public afin qu’un renderer alternatif réutilise les transforms
validés sans dépendre d’un payload shader privé.

## Créer un cylindre

`Scene3D.Geometry.Cylinder.make(radius:0.3, height:0.2, segments:24)` rend un
maillage fermé, centré sur son axe local Y. Le rayon vaut 0,5, la hauteur 1 et
la résolution 24 par défaut. Les dimensions sont positives et finies ; la
résolution doit être au moins 3 et permettre des indices sur 32 bits
(au plus 1073741822 segments, sous réserve de mémoire disponible).

Les côtés ont des normales radiales lissées et une couture UV dupliquée ; les
bouchons ont des normales Y distinctes et des UV planaires. Les triangles sont
orientés vers l’extérieur. Construire le mesh une fois, l’ajouter à `Meshes`,
puis partager son handle entre les instances. Une rotation de 90° autour de Z
place son axe sur X pour une roue.

[Consommateur exécutable](../../Tests/Consumer/Tests/Cylinder.sx).

## Ciel d’après-midi

Passez `ProceduralSky.afternoon()` à `Skybox.procedural` pour obtenir un ciel
bleu, une diffusion autour du soleil et un éclairage indirect chaud côté sol.
Orientez la lumière directionnelle à l’opposé de `sun_direction`. Réglez
`cloud_cover` entre 0 et 1 et faites varier `cloud_offset` dans les coordonnées
du bruit pour animer les nuages du fond. Le ciel échantillonne la densité
des cumulus sur douze points par rayon et estime leur ombrage en direction
du soleil. Une table de bruit périodique de 256 × 256 cellules contient
deux tranches adjacentes par texel. Le moteur interpole ces valeurs pour
chaque rayon visible. Les filaments plus proches glissent à une vitesse différente.
Les déplacements horizontaux de la caméra produisent une parallaxe entre
ces deux plans. Les nuages ne projettent pas d’ombres sur la scène.
Sur les surfaces éclairées, `haze_density`, en unités de monde inverses,
donne une transmission de `exp(-(densité * distance)²)`. Les trois réglages
valent zéro par défaut.

Une valeur positive de `Skybox.sun_scattering`, en unités de monde inverses,
diffuse la lumière solaire entre la caméra et les surfaces opaques ou masquées
qui utilisent l’éclairage. Selon l’épaisseur optique, le moteur prélève de 6 à
32 échantillons par rayon sur une carte d’ombres orthographique unique.
Il ignore les soleils sans ombres ou à cascades. La valeur par défaut est zéro.

Pour résoudre les rayons qui traversent des ouvertures étroites, réglez
`sun_ray_step` en unités de monde. Cet exemple suppose une scène en mètres.

```silex
let sky = Scene3D.Skybox.procedural(Scene3D.ProceduralSky.afternoon())
    ..sun_scattering = 0.0075 ..sun_ray_step = 0.4 ..sun_anisotropy = 0.55
```

Un pas positif active une intégration de la diffusion simple avec atténuation
exponentielle sur le trajet vers la caméra. Le moteur répartit de 1 à 64
échantillons par pixel et par soleil sur la distance visible. Le plafond
`sun_ray_max_steps` vaut 64 par défaut et reste compris entre 1 et 64.
Avec un plafond de 24 et un pas de 0,4 m, les rayons de plus de 9,6 m
espacent davantage les échantillons pour couvrir toute la distance.
Le coût baisse sur les longs trajets, au risque de rendre le grain plus
visible près des ouvertures étroites. Ce plafond exige un pas positif.
La phase de Henyey-Greenstein remplace alors la phase simplifiée. Elle est
isotrope à zéro. Une valeur positive de `sun_anisotropy` renforce les rayons
quand on regarde vers le soleil (défaut 0,55, limites −0,9 et 0,9).
Un pas nul conserve le mode précédent. La densité peut nécessiter un nouvel
ajustement en changeant de mode.

Avec une caméra en perspective et un pas positif, activez
`Skybox.sun_ray_half_resolution` pour intégrer les rayons du premier soleil
à une seule carte d’ombre sur une grille de largeur et hauteur divisées par
deux. Cette option est désactivée par défaut. La passe partage la profondeur
de l’occlusion ambiante ou la produit si nécessaire. Sur les surfaces opaques
éclairées, quatre voisins sont pondérés selon leur distance et leur profondeur.
Si aucun ne convient, le moteur recalcule le rayon au pixel courant. Les
autres soleils gardent leur calcul habituel. Le grain peut paraître plus doux
et les faisceaux très fins perdre un peu de contraste.

Quand l’occlusion ambiante est active, la passe de rayons applique aussi
son filtre bilatéral 3 × 3. Le profil indique alors
`Volumetric sunlight + occlusion filter`. À vue, géométrie opaque et réglages
d’occlusion constants, le moteur peut réutiliser les normales, la profondeur
et l’occlusion brute. Les passes correspondantes disparaissent du profil
pendant la réutilisation. Les rayons sont toujours intégrés à chaque image.
La reconstruction temporelle de l’image ou la présence de lots opaques
d’instances divisés en groupes spatiaux désactive cette réutilisation.

Avec ces rayons à demi-résolution, `Skybox.sun_contact_distance` fixe
la portée des ombres de contact en unités de la scène. Zéro les désactive
par défaut. Cinq échantillons de profondeur suivent la direction du soleil.
Seule sa lumière directe est atténuée. Les objets hors champ ne participent
pas. Tout obstacle visible dans le tampon de profondeur peut contribuer,
même si sa projection dans la carte d’ombre est désactivée.

Activez `Skybox.sun_ray_temporal` avec les rayons à demi-résolution pour
décaler les échantillons entre images. Une seconde cible RGBA16F conserve
la profondeur et la diffusion précédentes. La reprojection rejette les points
hors champ et les profondeurs incompatibles. Un déplacement de 0,5 unité
ou plus coupe l’historique. Cette option vise les décors à soleil fixe.

Chaque voisin de la projection précédente est vérifié séparément avant
interpolation. Un changement de densité, d’anisotropie, de pas ou de budget
réinitialise l’accumulation. Un changement de direction solaire d’au moins
0,001 en distance entre les deux vecteurs annule le poids de l’historique.

`Skybox.sun_ray_temporal_steps` limite le nombre de nouveaux échantillons
lorsque le poids de l’historique atteint 0,6. La valeur par défaut de zéro
conserve le budget habituel. Avec `sun_ray_max_steps = 24` et un plafond
temporel de 12, les zones stables prennent au plus 12 échantillons sur tout
le trajet. Les zones découvertes en prennent jusqu’à 24. Réduire ce plafond
peut augmenter le grain et les fluctuations à travers les petites ouvertures.
Les ombres mobiles à profondeur constante peuvent persister brièvement.

`AmbientOcclusion.horizons` remplace la spirale SSAO par deux coupes
orthogonales de six échantillons. Le calcul intègre le cosinus entre les
horizons visibles et conserve le filtre bilatéral. Le moteur répartit quatre
orientations et quatre décalages radiaux sur chaque groupe de 2 × 2 pixels
à demi-résolution. À profondeur constante, le filtre donne le même poids
aux quatre positions, ce qui réduit le scintillement lors des déplacements.
Les deux options sont
désactivées par défaut.

En HDR avec MSAA, l’occlusion par horizons utilise le même nombre
d’échantillons que la scène pour les normales et la profondeur à
demi-résolution. Un câble ou un chanfrein qui ne couvre qu’une partie
du pixel contribue ainsi à l’ombre. Le moteur tient compte de la longueur
de la normale moyenne pour préserver l’ombre entre deux faces.
Sur une face vue presque de profil, le centre du pixel peut tomber hors
du triangle. Lorsque l’écart de profondeur approche la tolérance du filtre,
le moteur utilise progressivement la profondeur d’un point couvert par
le triangle. Il conserve les positions au centre des pixels pour calculer
les normales.
Au bord d’une silhouette, la profondeur moyenne peut placer un obstacle
fictif entre deux surfaces. Quand la normale mélange plusieurs orientations,
le moteur réduit le poids de cet échantillon à mesure que l’écart de
profondeur augmente par rapport au rayon d’occlusion.
Cette passe nécessite une cible multisample supplémentaire. Avec la
reconstruction temporelle à résolution supérieure, la géométrie conserve
un seul échantillon par pixel.

Le calcul pondère progressivement les échantillons proches du plan tangent.
Sur une surface vue en biais, le moteur projette l’erreur de profondeur
sur la normale pour mieux conserver les contacts fins. Lorsque plusieurs
faces partagent un pixel, il rétablit progressivement la tolérance
complète pour limiter le scintillement des chanfreins.
Lorsque les rayons solaires à demi-résolution utilisent un historique temporel,
le moteur reprojette aussi l’occlusion ambiante. Il vérifie la profondeur
de chaque échantillon et réduit le poids de l’historique si l’occlusion change
fortement. Modifier les réglages d’occlusion réinitialise cet historique
commun. Ce traitement ne filtre pas la couleur finale.

Avec les rayons temporels à demi-résolution et `horizons`, chaque pixel
alterne entre quatre orientations et décalages. Quand la vue se stabilise
et que les entrées sont réutilisables, il complète le cycle en trois images supplémentaires,
puis conserve l’occlusion obtenue. La profondeur et les normales restent
en cache pendant ce cycle.

Avec les rayons à demi-résolution, le moteur normalise les poids de
l’occlusion lors du retour à pleine résolution. Si la somme des poids
validés par la profondeur tombe sous 0,5, il atténue progressivement
l’occlusion pour éviter de prolonger une ombre au-delà d’un contour.

## Éclairage indirect précalculé

Affectez à `Skybox.irradiance` un `Scene3D.IrradianceVolume` pour éclairer
les surfaces diffuses. Le premier centre est `origin`, le pas uniforme
`spacing` est positif et `layers` compte les couches Y. L’image RGBA8
linéaire contient au moins deux sondes par axe. Empilez les couches dans l’ordre Y croissant
à partir de la ligne zéro. Chaque couche juxtapose quatre tuiles XZ
(X en colonne, Z en ligne) pour les coefficients constant, X, Y, Z.
Pour chaque canal le shader calcule C + X·Nx + Y·Ny + Z·Nz en fonction
de la normale géométrique. Encodez C sur 255 et les coefficients signés
avec un biais de 128 après multiplication par 255. Utilisez un alpha de
255 pour les sondes valides et quatre pixels nuls pour une sonde exclue.

Le moteur interpole les sondes valides en espace monde. Ajustez `intensity`
pour régler le gain. Après une modification de la lumière précalculée,
invalidez les sondes de réflexion concernées. Voir le précalcul hors ligne
dans `FPSControllerTraining/Indirect.sx`.

## Variations de surface et feuillage

`Material.mottling` fait varier la couleur de base à trois échelles en
coordonnées monde. Réservez ce réglage aux surfaces fixes comme la pierre ou
le sol, car un objet mobile traverserait le motif. `Material.translucency`
permet aux surfaces fines de recevoir la lumière diffuse par l’arrière,
avec le même test d’ombre. L’opacité et les reflets restent inchangés.
Ces deux réglages vont de 0 à 1 et valent 0 par défaut.

Sur un matériau fixe, `Material.roughness_variation` module la rugosité
après lecture de la texture ORM. Le motif utilise les trois échelles de
`mottling` et fonctionne même si la variation de couleur est désactivée.

`Material.clearcoat` ajoute un vernis diélectrique qui partage la normale
de la surface. La lumière directe utilise un second lobe GGX. Le vernis
réfléchit le ciel ou la sonde locale, sans deuxième tracé en espace écran.
Sa rugosité `clearcoat_roughness` vaut 0,18 par défaut et reste comprise
entre 0,08 et 1. Les intensités de variation et de vernis vont de 0 à 1
et valent 0 par défaut. Activer l’une ou l’autre élargit aussi les reflets
lorsque les normales varient fortement à l’échelle du pixel.

`Material.relief` perturbe les normales avec un motif fixe en coordonnées
monde. `Material.shadow_gaps` ouvre des trouées dans les ombres projetées
du feuillage en gardant la silhouette opaque. Les ombres des lumières
ponctuelles restent pleines. `Material.wind_response` module les normales
selon `Skybox.wind_phase` en radians. Les sommets et les ombres restent fixes.
Ces trois réglages de matériau vont de 0 à 1 et valent 0 par défaut.

Pour une scène extérieure au sol horizontal, `Skybox.ground_bounce` ajoute
une approximation chaude du rebond diffus près de Y = 0. Son intensité vaut
zéro par défaut et décroît de moitié tous les 1,82 mètres environ.

Pour faire varier le rebond selon les zones ensoleillées, laissez
`ground_bounce` à zéro et réglez `sun_ground_albedo` sur la réflectance
linéaire du sol. Le noir par défaut désactive ce calcul.

```silex
let sky = Scene3D.Skybox.procedural(Scene3D.ProceduralSky.afternoon())
    ..sun_ground_albedo = Color.rgb(0.46,0.35,0.26)
    ..sun_ground_height = 0.0 ..sun_ground_radius = 1.65
```

Le moteur suppose un plan horizontal à `sun_ground_height` (Y = 0 par défaut).
Il interpole quatre lectures de la carte d’ombres orthographique de chaque
soleil sans cascades. `sun_ground_radius` fixe à la fois le pas de la grille
en unités de monde et la hauteur à laquelle le rebond diminue de moitié
(1 par défaut). Une valeur nulle ou négative le désactive. L’occlusion
ambiante atténue ce rebond diffus sur les surfaces non métalliques.
Les objets qui masquent le soleil sur le sol participent au calcul.
Le trajet du sol vers la surface ne fait pas l’objet d’un test de visibilité.

## Écarter la géométrie invisible

Passez une instance de `Scene3D.OcclusionCulling()` à `Scene3D.Plugin(culling:visibility)`
pour filtrer les plages d’indices de la vue principale. Sans boîte, seul le
champ de la caméra intervient. En perspective, `visibility.add_box(center,size)`
déclare un volume occultant aligné sur les axes du monde. Les deux vecteurs
`Math.Vec3` donnent le centre et les dimensions complètes. Gardez toute la boîte
à l’intérieur d’un solide opaque fermé et visible, en retrait des chanfreins.
Appelez `visibility.clear()` et redéclarez les volumes avant de déplacer ou
retirer leurs supports. Une boîte devant une ouverture peut masquer le décor.

Le moteur découpe les maillages opaques de 384 triangles ou plus en plages de
192 triangles. Le filtrage concerne les lots à modèle unique, de transformation
identité, sans animation par le vent. Regroupez les triangles voisins à la
construction du maillage. Les plages visibles contiguës partagent un appel.
Les ombres et les sondes conservent leurs propres tests de visibilité.
`frustum_triangles()` et `occluded_triangles()` comptent les rejets à la dernière
préparation, une fois par plage, même si plusieurs passes la réutilisent.
Mesurez aussi les appels de dessin et le temps par image sur votre parcours.

Pour les maillages statiques opaques, appelez `mesh.spatially_grouped()` une
fois avant l’ajout au catalogue. Le maillage retourné garde les sommets et
réordonne les plages complètes de 192 triangles par étendue et proximité
spatiale (ordre de Morton). Une plage finale incomplète reste en place.
Les sommets de chaque triangle gardent leur ordre. Le maillage source reste
intact. Évitez cette opération si l’ordre des triangles compte, par exemple
pour des surfaces transparentes, des faces superposées ou des identifiants
de triangles utilisés par l’application.

Avec `visibility.merge_gap_triangles = 192`, deux plages visibles séparées
par une seule plage rejetée partagent un appel. Le GPU reçoit aussi la plage
intermédiaire, qui disparaît des compteurs de rejet. Les plages masquées aux
extrémités restent écartées. Cette option indépendante vaut zéro par défaut.
Comparez le coût des triangles supplémentaires aux appels économisés.

## Limiter l’avance du CPU

Avec `Scene3D.Plugin(hdr:true, limit_render_ahead:true)`, le moteur demande une
barrière GPU lors de la soumission des cartes écran. Il soumet le Forward HDR
et ses effets avant d’attendre cette barrière. La boucle peut ainsi lire les
prochaines entrées pendant que le GPU termine le rendu. Cette option ne change
ni la profondeur de la file de présentation ni le mode de synchronisation.

L’option est désactivée par défaut. Elle reste sans effet si la scène ne
soumet pas de cartes écran ou de rendu HDR, pendant la prévisualisation de
l’occlusion et avec le profilage par passe. Comparer cadence et latence sur
la machine cible avant de l’activer.

## Profilage par passe

Créez un objet `Scene3D.PassProfile()` et passez-le au plugin avec
`Scene3D.Plugin(hdr:true, pass_profile:profile)`. Après la chauffe, appelez
`profile.reset()`. Chaque entrée de `profile.timings()` donne le nom de la
passe, son nombre d’exécutions `samples`, son cumul `total_ms` et son maximum
`peak_ms`. Divisez le cumul par le nombre d’exécutions pour obtenir la moyenne.
Une passe en cache peut être absente de la fenêtre mesurée.

Les passes écran, le Forward HDR, la reconstruction temporelle et le bloom
cumulent la surface de leurs cibles dans `total_pixels`. Lorsque ce compteur
est positif, `total_ms * 1000000 / total_pixels` donne le coût en ms par
mégapixel. Chaque pixel de la cible compte une fois, quel que soit le MSAA.
Le résultat inclut le travail fixe de la passe et la géométrie. Un compteur
nul indique que la surface de la passe est inconnue.

Ce diagnostic sépare les soumissions et attend que le GPU soit disponible
avant de chronométrer chaque soumission jusqu’au signal de fin. La durée
inclut la latence du pilote et de la synchronisation. Elle exclut
l’enregistrement des commandes. Les durées ne s’additionnent pas pour
prédire les FPS. Mesurez le débit avec `pass_profile:null` (par défaut).

La prépasse de profondeur partage la passe HDR Forward. La capture d’une
sonde regroupe les six faces et la génération des mipmaps. La composition
finale, la présentation et le rendu direct sans HDR appartiennent à la passe
partagée de GFX.Rendering et sont hors mesure.

## Spécialisation PBR

`Scene3D.Plugin(specialize_pbr:true)` active trois variantes du rendu Forward
pour les surfaces opaques éclairées à simple face avec textures d’albédo,
de normales et de métallicité/rugosité. Elles utilisent une carte écran
ou une sonde locale.

Une variante dédiée aux sondes locales traite directement le soleil unique
qui produit la carte de rayons à demi-résolution. Elle nécessite une texture
ORM commune, sans texture d’émission, sans réflexions en espace écran et
sans rebond solaire analytique du sol. Elle conserve les lumières ponctuelles
compatibles, le volume d’irradiance, l’émission constante et les ombres.
Le moteur réévalue ces conditions à chaque image.

Même sans spécialisation, le Forward et les captures de sondes lisent une
seule fois la texture ORM si l’occlusion et la métallicité/rugosité utilisent
la même image avec les mêmes décalage, échelle et rotation UV. Si une de ces
propriétés diffère, les deux lectures restent indépendantes.

À chaque image, le moteur vérifie qu’il y a au plus huit lumières, toutes
ponctuelles sans ombre ou directionnelles avec au plus une projection
d’ombre par lumière. Sinon, il reprend le shader général. Les panneaux,
le relief procédural, le vent et la translucidité restent sur le chemin
général. L’option est désactivée par défaut.

## Prépasse de profondeur

`Scene3D.Plugin(depth_prepass:true)` remplit la profondeur avec les lots
opaques visibles avant de calculer les matériaux. Les deux étapes partagent
la même passe GPU, la même résolution et les mêmes échantillons MSAA. Les
surfaces masquées et transparentes conservent leur traitement habituel.

Cette option est désactivée par défaut. Mesurez son effet sur la caméra et
le matériel visés. Elle peut économiser des calculs d’éclairage lorsque les
surfaces se recouvrent, mais soumet une seconde fois les triangles opaques.

## Reconstruction et reflets

Avec `Scene3D.Plugin(hdr:true, temporal_upscaling:true)`, une caméra perspective
décale ses échantillons sur quatre images. Le moteur reconstruit les couleurs
HDR à la résolution de sortie avant le tone mapping. Deux cibles RGBA16F
conservent la couleur et la profondeur, soit 16 octets par pixel de sortie.
La reprojection suit la caméra, vérifie la profondeur et limite la couleur
précédente aux couleurs voisines. Un redimensionnement ou un déplacement
d’au moins 0,5 unité coupe la réutilisation. Réservez ce mode à une sortie
opaque. Le moteur calcule les vecteurs de mouvement à demi-résolution pour
les maillages opaques rigides seuls dans leur lot et dont l’entité reste
identifiable. Les groupes d’instances et les déformations ne disposent
que du mouvement de caméra et peuvent laisser des traînées.

Le paramètre `hdr_target_fps` du plugin vaut zéro par défaut. Une valeur
positive adapte la résolution interne entre 70 et 100 % du plafond HDR,
par paliers de 7,5 points. La mesure porte sur les intervalles de boucle
sur une seconde et inclut le CPU et la présentation. Désactivez-la pour
les comparaisons à résolution fixe.

Avec `ReflectionProbe(..., ggx:true)`, chaque capture filtre les six faces
selon la rugosité. Le calcul demande une seconde cubemap temporaire.
Avec la reconstruction temporelle, `Skybox.screen_reflections` cherche aussi
les reflets des surfaces lisses dans l’image précédente. La sonde locale
reste visible hors champ ou quand le rayon ne rencontre aucune surface.
Les trois options sont désactivées par défaut.

## Composition HDR

`Scene3D.Plugin(hdr:true)` rend toute la scène 3D dans une cible RGBA16F
avant la conversion finale vers l’écran. Le rendu direct reste le choix par
défaut et prend le relais si le format ou le nombre d’échantillons requis
est indisponible. La cible a un fond noir en l’absence de ciel et sa profondeur
reste interne à la scène. Dessinez les interfaces après cette passe.

Le paramètre `hdr_max_height` du plugin limite la hauteur interne en pixels
en conservant les proportions. Zéro conserve la résolution native. Le
paramètre `hdr_samples` permet de choisir le MSAA de la scène indépendamment
de la sortie. Si la valeur est absente ou indisponible, la scène reprend
le nombre d’échantillons de la sortie. La composition et l’interface
conservent la résolution de la fenêtre.

En HDR, `ToneMapping.bloom` règle l’intensité du halo sur trois résolutions.
À zéro, le moteur saute les trois passes de filtrage. `ToneMapping.grading`
va de 0 à 1 et refroidit les ombres en réchauffant les hautes lumières.
Les deux effets sont désactivés par défaut. La vue isolée du SSAO les ignore.

En composition HDR, `ToneMapping.sharpness` accentue les détails avant
l’ajout du halo. Sa valeur est limitée à l’intervalle de 0 à 1. À zéro
(valeur par défaut), le shader ignore les quatre lectures voisines.
Le shader compare les voisins opposés sur chaque axe. Il atténue les
variations de contraste des traits fins lorsque le gradient change de signe
et réduit le gain près des bords très contrastés. Les reflets d’un pixel
peuvent ainsi paraître moins marqués en mouvement comme à l’arrêt.
