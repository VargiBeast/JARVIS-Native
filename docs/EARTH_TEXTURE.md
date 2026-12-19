# Earth texture (optional, recommended)

The holographic Earth uses **SceneKit**. Without a texture it renders a procedural blue holographic sphere. For a result much closer to the reference image, add a day-map Earth texture.

## Recommended source

NASA Blue Marble / Visible Earth (public domain):

- https://visibleearth.nasa.gov/collection/1484/blue-marble
- Or any equirectangular Earth day map (2K or 4K)

## How to add

1. In Xcode, open the JARVIS package / app target.
2. Add an Asset Catalog if one does not exist, or add the image to the app bundle resources.
3. Name the image set **`earth_day`** (or **`Earth`**).
4. Rebuild and run.

`OrbVisualizerView` checks `NSImage(named: "earth_day")` then `"Earth"` and applies it as diffuse + soft emission for the holographic look.

Night-lights / specular / normal maps can be layered later for even higher fidelity.
