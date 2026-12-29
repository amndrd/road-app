# Road (nom provisoire)

Prototype d'app iPhone de conduite : une carte 3D sombre, un itinéraire turquoise et une voiture vue de derrière. Le trajet est simulé, il n'y a pas encore de GPS.

![Seattle, Paris et la route des Crêtes](docs/apercu.png)

**Règle du projet :** l'app ne doit jamais encourager la course ou la vitesse sur route publique. Elle n'affiche donc ni vitesse ni chrono.

## Fonctions
- Vue 2D ou 3D, avec les immeubles qui sortent du sol au changement
- Glisser pour déplacer la carte, pincer pour zoomer, bouton pour recentrer
- Flèches aux virages, noms de rues, feux et radars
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
La voiture et les arbres sont originaux, fabriqués par un script Blender :

```sh
blender --background --factory-startup --python Tools/make_models.py -- App/Resources
```

## Données
Parcours, feux et radars : © contributeurs OpenStreetMap ([ODbL](https://www.openstreetmap.org/copyright)), via OSRM. Fond de carte : © Mapbox, © OpenStreetMap.
