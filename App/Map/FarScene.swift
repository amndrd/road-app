import MapboxMaps
import UIKit

/// Vue de loin : noms des villes, des pays et des mers, et frontières discrètes. Rien de tout cela ne s'affiche en ville.
@MainActor
enum FarScene {
    /// Les noms s'effacent avant que les rues et la voiture n'arrivent.
    private static let near = 13.0

    static func add(to map: MapboxMap, below layer: String) throws {
        try map.addSource(withId: "landcover", properties: ["type": "vector", "url": "mapbox://mapbox.mapbox-terrain-v2"])
        for item in [land, woods, water] { try map.addLayer(with: item, layerPosition: .at(0)) }
        for (above, below) in [("far-woods", "far-land"), ("far-water", "far-woods")] { try map.moveLayer(withId: above, to: .above(below)) }
        for item in [veil, borders, towns, countries, seas, blocker] { try map.addLayer(with: item, layerPosition: .below(layer)) }
    }

    private static let name: [Any] = ["coalesce", ["get", "name_fr"], ["get", "name"]]

    /// Vu de loin, le sol de Mapbox est un patchwork de verts : on le recouvre peu à peu d'un sol uni, sous les routes.
    private static let cover: [Any] = ["interpolate", ["linear"], ["zoom"], 10.5, 1, 12.5, 0]

    private static var land: [String: Any] { [
        "id": "far-land", "type": "background", "maxzoom": 12.5, "slot": "bottom",
        "paint": ["background-color": StyleColor(MapTheme.current.land).rawValue, "background-emissive-strength": 0.6, "background-opacity": cover] as [String: Any]
    ] }

    /// Atténue les routes : de très loin, elles ne sont plus qu'une trame discrète.
    private static var veil: [String: Any] { [
        "id": "far-veil", "type": "background", "maxzoom": 9.5, "slot": "middle",
        "paint": ["background-color": StyleColor(MapTheme.current.land).rawValue, "background-emissive-strength": 0.6,
                  "background-opacity": ["interpolate", ["linear"], ["zoom"], 5, 0.5, 9.5, 0]] as [String: Any]
    ] }

    private static var woods: [String: Any] { [
        "id": "far-woods", "type": "fill", "source": "landcover", "source-layer": "landcover", "maxzoom": 12.5, "slot": "bottom",
        "filter": ["==", ["get", "class"], "wood"],
        "paint": ["fill-color": StyleColor(MapTheme.current.lawn).rawValue, "fill-emissive-strength": 0.6, "fill-antialias": false,
                  "fill-opacity": ["interpolate", ["linear"], ["zoom"], 5, 0.55, 10.5, 0.8, 12.5, 0]] as [String: Any]
    ] }

    private static var water: [String: Any] { [
        "id": "far-water", "type": "fill", "source": "streets", "source-layer": "water", "maxzoom": 12.5, "slot": "bottom",
        // Plus vive de loin, car le voile des routes la ternit.
        "paint": ["fill-color": ["interpolate", ["linear"], ["zoom"], 5, StyleColor(MapTheme.current.farWater).rawValue, 9.5, StyleColor(MapTheme.current.water).rawValue], "fill-emissive-strength": 0.6, "fill-opacity": cover] as [String: Any]
    ] }

    /// Réserve la place du point bleu : le nom de la ville où l'on est se range à côté au lieu de passer dessous.
    private static var blocker: [String: Any] { [
        "id": "far-blocker", "type": "symbol", "source": MapScene.ID.position, "maxzoom": near,
        "layout": ["icon-image": "puck", "icon-size": 0.6, "icon-allow-overlap": true, "icon-ignore-placement": false] as [String: Any],
        "paint": ["icon-opacity": 0]
    ] }

    private static var borders: [String: Any] { [
        "id": "far-borders", "type": "line", "source": "streets", "source-layer": "admin", "maxzoom": 11, "slot": "middle",
        "filter": ["all", ["==", ["get", "admin_level"], 0], ["==", ["get", "maritime"], "false"], ["==", ["get", "disputed"], "false"],
                   ["match", ["get", "worldview"], ["all", "US"], true, false]],
        "layout": ["line-join": "round", "line-cap": "round"],
        "paint": ["line-color": StyleColor(MapTheme.current.border).rawValue, "line-emissive-strength": 1,
                  "line-width": ["interpolate", ["linear"], ["zoom"], 4, 1.2, 10, 2.2], "line-dasharray": [2.5, 1.5],
                  "line-opacity": ["interpolate", ["linear"], ["zoom"], 9, 0.9, 11, 0]] as [String: Any]
    ] }

    private static func label(_ id: String, _ source: String, _ filter: [Any], font: String, size: [Any], color: UIColor,
                              zooms: ClosedRange<Double>, layout: [String: Any] = [:]) -> [String: Any] {
        ["id": id, "type": "symbol", "source": "streets", "source-layer": source, "minzoom": zooms.lowerBound, "maxzoom": zooms.upperBound,
         "filter": filter,
         "layout": ["text-field": name, "text-font": [font, "Arial Unicode MS Regular"], "text-size": size, "text-max-width": 8,
                    "text-padding": 6].merging(layout) { _, new in new },
         "paint": ["text-color": StyleColor(color).rawValue, "text-emissive-strength": 1,
                   "text-halo-color": StyleColor(MapTheme.current.ground).rawValue, "text-halo-width": 1.4,
                   "text-opacity": ["interpolate", ["linear"], ["zoom"], zooms.upperBound - 0.8, 1, zooms.upperBound, 0]] as [String: Any]]
    }

    /// Peu de noms à la fois : les plus grandes villes d'abord.
    private static var towns: [String: Any] { label(
        "far-towns", "place_label",
        ["all", ["==", ["get", "class"], "settlement"], ["<=", ["get", "filterrank"], ["step", ["zoom"], 1, 7, 2, 10, 3]]],
        font: "DIN Pro Medium",
        size: ["interpolate", ["linear"], ["zoom"], 4, ["step", ["get", "symbolrank"], 14, 8, 12], 11, ["step", ["get", "symbolrank"], 20, 9, 17, 12, 14]],
        color: MapTheme.current.placeText, zooms: 3...near, layout: [
            "symbol-sort-key": ["get", "symbolrank"], "text-variable-anchor": ["center", "top", "bottom", "left", "right"], "text-radial-offset": 1.3]) }

    private static var countries: [String: Any] { label(
        "far-countries", "place_label", ["==", ["get", "class"], "country"], font: "DIN Pro Bold",
        size: ["interpolate", ["linear"], ["zoom"], 4, 13, 7, 18], color: MapTheme.current.countryText, zooms: 1...7,
        layout: ["text-transform": "uppercase", "text-letter-spacing": 0.12]) }

    private static var seas: [String: Any] { label(
        "far-seas", "natural_label", ["match", ["get", "class"], ["sea", "ocean", "bay"], true, false], font: "DIN Pro Italic",
        size: ["interpolate", ["linear"], ["zoom"], 4, 13, 9, 17], color: MapTheme.current.shore, zooms: 1...10,
        layout: ["symbol-placement": "point"]) }
}
