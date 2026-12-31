# Road (nom provisoire)

Prototype d'app iPhone de conduite : une carte 3D, claire le jour et sombre la nuit, un itinéraire bien visible et une voiture vue de derrière. Elle suit votre vraie position, ou un trajet de démonstration.

![Seattle, Paris et la route des Crêtes](docs/apercu.png)

**Règle du projet :** l'app ne doit jamais encourager la course ou la vitesse sur route publique. Elle n'affiche donc ni vitesse ni chrono.

## Fonctions
- « Ma position » : balade libre avec le GPS de l'iPhone. La voiture se pose sur la rue la plus plausible, dans une bande de son sens, tourne en même temps que la vraie grâce au gyroscope et ralentit si le signal se perd. À l'arrêt, elle reste garée au bord de la rue même si l'on marche ou entre dans un bâtiment ; elle peut quitter la route pour une cour ou un chemin
- Vue 2D ou 3D, avec les immeubles qui sortent du sol au changement
- Glisser pour déplacer la carte, pincer pour zoomer, tourner ou incliner à deux doigts, bouton pour recentrer
- Ville vivante : villas, rangées, maisons de ville, immeubles et commerces reconnus à leur forme et à leurs voisins, monuments, arbres, parcs meublés, reflets sur l'eau
- Flèches aux virages, noms de rues, feux et radars
- Garage : 17 voitures low poly, couleurs de carrosserie, de bandes et de jantes au choix ; les roues tournent quand la voiture avance
- Le choix de la voiture est purement visuel : aucune ne change la conduite
- Apparence automatique, claire ou sombre : le lever et le coucher du soleil sont calculés sur l'iPhone
- Quatre styles de carte au choix, chacun de jour et de nuit : Signature, Classique, Minimal, Maquette
- Trois niveaux de détail, valables pour tous les styles : Épuré, Normal, Détaillé (gares, stations-service, parkings, hôpitaux, musées)
- Six lieux de démo : Seattle, Bruxelles (centre et E40), Paris, New York, Vosges

Les radars viennent d'OpenStreetMap et sont incomplets. Aucun n'est inclus pour la France. Les règles changent selon le pays.

## Vie privée
La position et les mouvements de l'iPhone servent seulement pendant que l'app est ouverte. Ils ne sont ni enregistrés ni partagés avec d'autres personnes. Mapbox reçoit les demandes de carte du quartier affiché ; ses statistiques d'utilisation sont coupées par défaut.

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
L'emprise au sol, la hauteur et les commerces viennent de la carte. À Bruxelles, les hauteurs et les niveaux de toit viennent d'un relevé officiel (voir Données). Les façades, les toits et le mobilier des parcs en sont déduits : ils ne montrent pas la réalité. Un même lieu garde toujours le même décor. Les petites rues dont la carte ignore la vraie largeur sont élargies d'après l'espace entre les façades.

## Données
Parcours, feux et radars : © contributeurs OpenStreetMap ([ODbL](https://www.openstreetmap.org/copyright)), via OSRM. Fond de carte : © Mapbox, © OpenStreetMap.

Hauteurs à Bruxelles : [UrbIS - Constructions 3D](https://geobru-geonetwork.irisnet.be/geonetwork/srv/api/records/e9ec2aa4-cffd-11ee-bccc-00090ffe0001), Région de Bruxelles-Capitale, domaine public (CC0), version du 5 décembre 2026. `Tools/niveaux/fabrique.sh` en tire `App/Resources/bruxelles.niveaux`.
