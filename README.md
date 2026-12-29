# Road (nom provisoire)

Prototype d'app iPhone de conduite : une carte 3D sombre, un itinéraire turquoise et une voiture vue de derrière. Le trajet est simulé, il n'y a pas encore de GPS.

![Seattle, Paris et la route des Crêtes](docs/apercu.png)

**Règle du projet :** l'app ne doit jamais encourager la course ou la vitesse sur route publique. Elle n'affiche donc ni vitesse ni chrono.

## Fonctions
- Vue 2D ou 3D, avec les immeubles qui sortent du sol au changement
- Glisser pour déplacer la carte, pincer pour zoomer, tourner ou incliner à deux doigts, bouton pour recentrer
- Ville vivante : façades et toits variés dans toutes les villes, monuments, arbres, parcs meublés, reflets sur l'eau
- Flèches aux virages, noms de rues, feux et radars
- Garage : 17 voitures low poly, couleurs de carrosserie, de bandes et de jantes au choix ; les roues tournent quand la voiture avance
- Les voitures de circuit se regardent seulement : elles attendent le mode Course, réservé aux circuits fermés
- Six lieux de démo : Seattle, Bruxelles (centre et E40), Paris, New York, Vosges

Les radars viennent d'OpenStreetMap et sont incomplets. Aucun n'est inclus pour la France. Les règles changent selon le pays.

## Lancer l'app
Il faut Xcode 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen) et une clé publique Mapbox.

```sh
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # puis y coller la clé
xcodegen generate
open RoadApp.xcodeproj
```

## Modèles 3D
Les voitures partent de modèles Sketchfab, modifiés : roues séparées, matières renommées, ailerons et proportions changés, nouvelles carrosseries.

| Modèle d'origine | Auteur | Licence | Voitures de l'app |
|---|---|---|---|
| [Asset of low-poly cars](https://sketchfab.com/3d-models/asset-of-low-poly-cars-9ecf9b46cd5f4ce483feed56116599f2) et [Part 2](https://sketchfab.com/3d-models/asset-of-low-poly-cars-part-2-55e75735c7144234b7016d0f7fa50dd4) | Qualix_studio | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | toutes, sauf Classique |
| [Low Poly Car](https://sketchfab.com/3d-models/low-poly-car-93971323324243468f24d7da9d18f617) | Creative Mango | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) | Classique (`classique.glb`, sous la même licence) |

Pour les refaire, décompressez les archives dans `SOURCES/a` (Low Poly Car) et `SOURCES/c` (Part 2). `Design/voitures.blend` contient toute la gamme.

```sh
blender --background --factory-startup --python Tools/make_cars.py -- SOURCES App/Resources/Cars Design/voitures.blend
blender --background --factory-startup --python Tools/make_models.py -- App/Resources   # arbres, toits et parcs, originaux
```

## Décor
Les façades, les toits et le mobilier des parcs sont inventés à partir du plan des bâtiments et des parcs : ils ne montrent pas la réalité. Un même lieu garde toujours le même décor.

## Données
Parcours, feux et radars : © contributeurs OpenStreetMap ([ODbL](https://www.openstreetmap.org/copyright)), via OSRM. Fond de carte : © Mapbox, © OpenStreetMap.
