# GFX.Scene3D

`GFX.Scene3D` owns 3D scene data, its geometry, and the tools that genuinely
act on this domain: materials, lights, shadows, selection, and transform
gizmos. None of these concepts belongs to `GFX.Rendering` or a supposed
`Editor3D` domain.

The executable `Silex-Examples/Sources/VectorFontShowcase/Main.sx` provides the
four small `required_*` helpers that make the application's error policy
explicit; its core usage is:

```silex
use GFX.Scene3D.Material as Material3D
use GFX.Scene3D.Rotator as Rotator3D
use GFX.Scene3D.Transform as Transform3D
```

Mesh, grid, sprite, lighting, shadow, selection, and outline shaders live under
`Shaders/`. An alternative renderer can consume the public components,
use these assets as references, or provide its own shaders through `GFX.GPU`.
`Selection` and `TransformGizmo` remain explicit subdomains of `Scene3D`.

When a scene contains no ambient, sun, point, spot, cube-projector, or
tube-projector light component, the renderer supplies a camera-relative studio
rig with neutral ambient, key, fill, and rim illumination. Adding any explicit
light component disables this viewport fallback.

## Viewport axis

`ViewportAxis` displays the six world-axis directions relative to the active
3D camera. Positive X, Y, and Z directions use filled labeled markers; their
opposites use outlined markers. The overlay is presented in the top-right
logical viewport through the existing Canvas and Scene2D capabilities.

`ViewportAxisController` is deliberately separate. It tracks marker hover,
maps a left click to the corresponding front, back, left, right, top, or bottom
orientation while preserving the perspective projection and orbit distance,
and orbits the camera when the pointer drags the circular background. When the
application has no `ViewportCamera` resource, it leaves the display active and
performs no camera action.

The flattened plugin catalog keeps dimensional names where 2D and 3D concepts
can meet:

```silex
use GFX.Plugins

application
    ..add_plugin(Plugins.ViewportAxisController3D())
```

`ViewportAxis.Settings` configures its top-right margin, square size, render
layer, resting and hovered circular backgrounds, and X/Y/Z colors.
`ViewportAxisController.Settings.button` selects the pointer button used for
preset views and circular-background orbit.

`ViewportAxisController3D` installs the axis widget, a viewport camera, and
the required 2D/3D scenes. Add `ViewportAxis3D`, `ViewportCamera3D`, or `Window`
explicitly to customize their settings, in either order before `run()`. An
explicit `FirstPersonCamera3D` is preserved without adding another viewport camera.

`Plugins.Scene3D` installs the ECS and generic rendering dependencies, owns the
built-in mesh cache, and registers a depth-aware Scene3D pass. Applications
remain free to omit it and consume `World`, `Meshes`, camera, material, and
light values from an alternative renderer.

```silex
application.add_plugin(Plugins.Scene3D())
```

With `Plugins.BundleManager`, this Plugin may remain global so catalogs,
pipelines, and batches survive transitions. It automatically extends Bundles
with the same `Plugins.Scene3D`, whose preparation systems read their local
`World`. `Plugins.Scene2D` follows the same rule and both domains may prepare
one Bundle's content.

```silex
application
    ..add_plugin(Plugins.Scene2D())
    ..add_plugin(Plugins.Scene3D())
    ..add_plugin(Plugins.BundleManager(bundle))
```

A self-contained Bundle may install `Plugins.Scene3D()` itself to own its
window and rendering stack.

## PBR materials

`Material` describes scalar surface properties. Optional image maps and raster
state live in the `MaterialSettings` ECS component; `MaterialTextures` groups
its texture inputs without becoming another component:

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

The forward renderer supports base-color, normal, metallic-roughness,
occlusion, and emission textures. Alpha masks discard below `alpha_cutoff`;
blended surfaces render after opaque surfaces, from far to near, without depth
writes. Texture transforms carry offset, scale, and rotation. The default
sampler repeats, filters linearly, generates mipmaps, and uses anisotropic
filtering.

## Local reflection probes

Share one probe across the lit opaque materials in a room. Place its
capture point in open space strictly inside the world-space bounds of the
room. Face resolution must be a power of two from 16 to 1024 (default 256).

```silex
var room = Scene3D.ReflectionProbe(
    position:Math.Vec3(0.0,7.0,0.0),
    minimum:Math.Vec3(-30.0,-0.5,-40.0),
    maximum:Math.Vec3(30.0,14.0,40.0),
    resolution:512)
var settings = Scene3D.MaterialSettings(reflection_probe:room)
```

The renderer captures six HDR views on first use. These include opaque and
masked meshes, available shadows and the visible sky. Translucent surfaces,
Canvas panels and recursive reflections are excluded. Call `room.invalidate()`
after changing the scenery or lighting. Moving the camera or adjusting
`room.intensity` (default 1) requires no new capture.

Box projection corrects room parallax. Interior objects remain approximate.
Roughness selects the mip level. Outside the box or on devices without HDR
cube render targets, materials keep their usual environment. A 512-pixel
probe occupies about 16 MiB per renderer including mipmaps.

## Sprites and billboards

`Sprite` renders an image on a 3D quad without a mesh or PBR material.
`Billboard.none` follows the `Transform` rotation, `face_camera` faces the full
camera pose, and `face_camera_y` preserves the world's vertical axis.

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

Sprites and transparent meshes share one far-to-near ordering. Adjacent
sprites using the same image and sampler are submitted as one instanced draw,
even when their billboard modes differ. The pipeline tests against opaque
depth but does not write depth. `region(...)`, `sampling(...)`, `pivot`,
`size`, and `color` remain per-instance properties.

## Imported models

`GFX.Assets.Model` remains a portable decoded value. `Scene3D.instantiate` is the
explicit bridge that converts its geometries and transforms, registers its
images, and spawns the corresponding mesh and material entities:

```silex
use GFX.Assets.GLTF
use GFX.Scene3D

let model = GLTF.load("Assets/Models/Robot.glb")
let instance = Scene3D.instantiate(model, world, meshes, images)
print("$(instance.entities.count()) primitives")
```

`ModelInstance` contains the spawned entities and roots. Procedural geometry
remains independent from imported assets: `Geometry.Cube.make()`,
`Geometry.Plane.make()`, and future generators continue to produce native
`Scene3D.Geometry.Mesh` values for `Meshes.add`.

Call `instance.remove(world, meshes, images)` with the original world and
stores to remove the entities and release the assets created for that instance.

## Planar vector text

`Scene3D.Text` converts a shaped `GFX.Font.GlyphRun` into physical triangles.
Its plane supplies an origin and two non-zero, non-collinear 3D axes. Font's
Y-up coordinates are preserved, the normal is the normalized cross product of
the axes, and the resulting mesh then follows the ordinary `Mesh`, `Material`,
lighting, and shadow-map path.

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

`Meshes` owns a bounded cache of 1,024 tessellations keyed by face,
variations, synthesis, glyph, and tolerance, but not by size, color,
placement, camera, or light. Text at different sizes therefore shares the same
normalized triangles. `text_cache_stats()` exposes hits, tessellations, and
placements for tests and profiling.

`add_canvas_text` also accepts a vector-compatible `Canvas.TextLayer`,
preserves its placement and color, and explicitly adapts its Y-down
coordinates. A bitmap/color glyph without an outline fails before the frame
with a `TextError` naming its face, glyph, and cluster. `text_bounds(handle)`
returns the physical mesh bounds.

Text remains a zero-thickness surface: enable `double_sided` when it must be
visible or cast its shadow from both sides. The same face state applies to the
color, directional-shadow, and point-shadow passes. `casts_shadows:false`
removes the mesh from the shadow pass. The existing `opaque` and `mask` modes
work without an alpha texture because the triangles already describe the
silhouette and its holes. Extrusion, bevels, and side walls are outside this
version.

## Canvas panels and planar geometry

`CanvasPanel` retains a Canvas on a rectangular Scene3D surface. Its logical
frame, fixed density, and world size are independent; the texture is exactly
`ceil(frame * density)` pixels. The public `CanvasPanels` resource reports
surface updates, cache hits, and shadow passes separately. Moving the panel or
a light does not rerasterize the Canvas; changing the drawing only refreshes
its own surface.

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

The dedicated material samples the premultiplied linear surface, converts it
to straight alpha for lighting, and premultiplies blend output again. The
`opaque`, `mask`, `blend`, and `unlit` modes are explicit. Alpha-mask shadows
sample Canvas coverage instead of projecting the full rectangle. Blend
surfaces keep Scene3D's normal transparency-ordering limitations.

`Meshes.add_canvas_geometry` expresses the other intent. It converts vector
shapes, linear gradients, and outlined text into physical positions, normals,
and UVs through a `PlaneMapping`. Circles and rounded rectangles are actually
tessellated, so their shadows preserve the silhouette. Group clips, ImagePaint,
raster effects, degenerate frames, and collinear axes fail explicitly; use
`CanvasPanel` for those cases. The conversion does not create extrusion or
bevels. `CanvasPanel` preserves rectangular clipping and layer effects through
the Scene2D surface compositor.

## Camera-fitted sun shadows

A `SunLight` whose `shadow_follows_camera` value is enabled distributes its
shadow atlas space across four stabilized cascades fitted to the active camera
frustum. Each cascade uses the tight light-space bounds of its eight frustum
corners instead of enclosing their diagonal in a square bounding sphere. The
split distribution favors the first meters around the camera and progressively
reduces precision toward `shadow_distance`. This keeps nearby contact shadows
sharp without wasting texels on unseen space. Setting
`shadow_follows_camera` to `false` preserves the fixed orthographic projection
defined by `shadow_center`, `shadow_size`, and `shadow_depth`.

`shadow_distance` is the intended world-space quality boundary for a moving
camera. A zero value retains the legacy range derived from `shadow_size` and
`shadow_depth`; an explicit positive value is preferable for world scenes.

By default, the renderer derives the four cascade endings automatically.
`shadow_cascade_distances` can instead provide four strictly increasing world
distances whose last value does not exceed `shadow_distance`. A zero or invalid
vector keeps the automatic distribution. This is useful when small details are
limited to the first cascade but must retain their shadows farther from the
camera:

```silex
var sun = Scene3D.SunLight()
sun.shadow_distance = 45.0
sun.shadow_cascade_distances = Math.Vec4(22.0, 31.0, 38.0, 45.0)
```

The renderer selects a sampled D32 shadow format when available, then falls
back to D24 or D16. Shadow casters use slope-aware raster depth bias before
filtering. Back-face culling remains enabled for single-sided materials, while
`double_sided` disables it in shadow maps too. Four sun
cascades occupy an 8192 atlas, preserving 4096x4096 effective texels per
cascade. This matches the spatial shadow resolution used by the historical
WorldDemo instead of enlarging a 2048-tile edge with filtering.

Sun shadows use percentage-closer soft shadows through
`Shadow.sun().softness`: eight depth taps estimate the nearest blockers, then a
16-tap Poisson PCF adapts the penumbra to their separation from the receiver.
All 16 bilinear comparisons run even when the eight depth taps agree.
This keeps the edge of a magnified penumbra continuous. Setting
`sun.shadow.softness` to zero selects one bilinear comparison.

Adjacent sun cascades overlap by eight percent and blend across that shared
range. Resolution and bias therefore change progressively instead of producing
a hard line at a cascade boundary.

## Fixed shadows and point lights

When one fixed sun shares the atlas with point lights, the renderer sizes
their six faces using the longest point light range and the width of the
sun projection. It packs them below the sun map when this gives the sun
more pixels than a uniform grid.

The renderer blends adjacent faces only within the overlap of their
91-degree projections. Near a tile edge, the filter radius shrinks to
keep bilinear taps inside the tile. This prevents a riser beyond the
lit point from shadowing the tread at a seam.

Soft point shadows probe the center and perimeter of the filter. If all five
comparisons are fully lit or all are fully shaded, filtering stops early.
Otherwise it completes all sixteen taps. For sunlight, if all eight probes and the center are in shadow, the
renderer skips filtering when the kernel fits within the search radius. These approximations can soften details smaller than
the spacing between probes.

With `Scene3D.Plugin(cache_shadows:true)`, moving a point light clears and
redraws only its six faces when the atlas layout and casters stay stable.
Shadow counters include one clear triangle per updated face and read zero
when the entire atlas is reused. Changes to caster geometry or transforms
require a full redraw. Camera-dependent cascades and shadow-casting Canvas
panels prevent reuse. Caching is off by default.

## Automatic batching

The built-in renderer automatically instances compatible opaque and alpha-mask
entities that share their mesh, material values, textures, and raster state.
The same persistent instance buffers feed the forward and shadow passes. Static
matrix contents stay on the GPU until their transforms change. Batches with a
finite shadow distance are divided into persistent spatial chunks. Those chunks
are rejected against the camera frustum before the forward draw, then against
both each cascade frustum and the configured detail distance before a sun-shadow
draw. Blended entities remain individual draws so their far-to-near ordering
stays correct.

Small repeated details can restrict how far and through how many sun cascades
they cast shadows. A zero `shadow_distance` keeps the unbounded default;
`shadow_cascades` accepts one through four. The renderer derives and culls its
spatial chunks internally:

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

`casts_shadows:false` removes an object from every shadow pass without hiding
it from the color pass.

Normal ECS usage does not require a batching component: applications can keep
spawning `Transform`, `Mesh`, `Material`, and optional `MaterialSettings`
components. For thousands of static repetitions, `Instances` stores every
local transform on one entity and avoids scanning thousands of equivalent ECS
entities each frame. Changing the collection through `replace`, `append`, or
`clear` increments its revision and refreshes its GPU buffers.

`Rendering.Stats` exposes color and shadow draw, instance, and triangle work
separately, in addition to their totals and the pipeline, pass, uniform, and
texture work.

## Procedural scatter

`Scatter` deterministically generates ordinary `Transform` values from a seed.
Its horizontal spawn area can be a box or a circle; additional areas can be
excluded. Position, Euler rotation, uniform or per-axis scale, soft edges, and
center-to-edge scale variation can be configured independently:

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

Scatter stays independent from assets and ECS recipes: the same placements can
instantiate a mesh, several entities forming one object, an `Instances`
component for a dense static field, or another consumer's components.
Compatible generated entities are picked up by automatic batching. A seed
always reproduces the same placements and variations. An impossible exclusion
can yield fewer transforms than requested after bounded placement attempts.

## Depth precision

Scene3D uses the depth format configured in `Rendering.Plugin.Settings` for
camera rendering and the SSAO depth test. For large scenes,
`depth_format:GPU.TextureFormat.depth32_float` reduces depth conflicts between
distant surfaces. Shadow maps retain their own format.

## Ambient occlusion

The plugin installs the `Resources.AmbientOcclusion3D` resource (also
`Scene3D.AmbientOcclusion`). It is off by default. Add
`..add_resource(Resources.AmbientOcclusion3D(enabled:true))` to the application
or change `enabled` in an update system.

The default `radius` is 0.85 world units and `strength` defaults to 1.
With `enabled:true`, set `visualize` to show the filtered map alone in
greyscale. White indicates no occlusion. Zero strength gives a white map
in this view and skips SSAO in normal rendering. Zero radius disables both modes.

Three passes at half width and height record geometric normals and depth
for opaque meshes, estimate occlusion with 12 samples per pixel and apply
a depth-aware 3 × 3 filter. Textures are reused between frames. All three
passes contribute to draw and triangle counts.

The effect modulates ambient and environment lighting alongside the material
occlusion texture. Direct lights, emission and sky remain unchanged.
Transparent and alpha-masked surfaces do not participate. Off-screen objects
and hidden surfaces cannot occlude neighbours with this screen-space
technique (SSAO).

## Tone mapping

Tone mapping is part of the Scene3D mesh shading contract rather than a
generic rendering concern. `Shaders/Mesh.hlsl` contains the Reinhard,
ACES, Khronos PBR Neutral, Filmic, and AgX operators. Filmic and AgX use the
RGBA16F lookup tables under `Assets/ToneMapping/`.

```silex
use GFX.Scene3D.ToneMapping as ToneMapping3D
use GFX.Scene3D.ToneMapping.Tables

let settings = ToneMapping3D.agx(exposure:0.5)
let tables = Tables.bundled()
```

`Tables` is public so an alternative renderer can reuse the same validated
transforms instead of depending on a private shader payload. The generation
script lives at `Tools/GenerateToneMappingLUTs.py`.

## Create a cylinder

`Scene3D.Geometry.Cylinder.make(radius:0.3, height:0.2, segments:24)` returns a
closed mesh centered on local Y. Defaults are radius 0.5, height 1 and 24
segments. Dimensions must be positive and finite; segment count must be at
least 3 and fit 32-bit indices (at most 1073741822 segments, subject to available
memory).

Sides use smooth radial normals and a duplicated UV seam; caps use separate
Y normals and planar UVs. Triangles face outward. Build the mesh once, add it
to `Meshes`, then share its handle among instances. A 90° rotation about Z
places its axis on X for a wheel.

[Executable consumer](../../Tests/Consumer/Tests/Cylinder.sx).

## Afternoon sky

Pass `ProceduralSky.afternoon()` to `Skybox.procedural` for a blue sky,
forward scattering around the sun and a warm ground hemisphere. Point the
directional light opposite the sky's `sun_direction`. Set `cloud_cover`
between 0 and 1 and advance `cloud_offset` in cloud noise coordinates to
animate the background. The sky samples cumulus density at twelve points
per ray and estimates self-shadowing along the sun direction. A periodic
256 × 256 noise table stores two adjacent slices per texel. The renderer
interpolates these values along each visible ray. Nearby wisps
drift at a different speed. Horizontal camera movement produces parallax
between the two layers. Clouds cast no shadows on the scene. On lit meshes,
`haze_density` in inverse world units gives a transmittance of
`exp(-(density * distance)²)`. All three controls default to zero.

Set `Skybox.sun_scattering` to a positive inverse length to scatter direct
sunlight between the camera and lit opaque or masked geometry. The effect
samples a single orthographic shadow map 6 to 32 times per ray depending on
optical depth. It skips cascaded and unshadowed suns. The default is zero.

To resolve rays through narrow openings, set `sun_ray_step` in world units.
This example assumes metres.

```silex
let sky = Scene3D.Skybox.procedural(Scene3D.ProceduralSky.afternoon())
    ..sun_scattering = 0.0075 ..sun_ray_step = 0.4 ..sun_anisotropy = 0.55
```

A positive step enables single scattering with exponential attenuation
toward the camera. The renderer takes 1 to 64 samples per pixel per sun,
increasing the spacing on longer rays to cover the entire visible segment.
The `sun_ray_max_steps` cap defaults to 64 and is clamped to 1–64.
With a cap of 24 and a 0.4 m step, rays longer than 9.6 m use wider spacing.
This reduces work on long rays and can increase noise near narrow openings.
The cap applies only to positive steps.
The Henyey-Greenstein phase replaces the simplified phase. Zero anisotropy
gives isotropic scattering. Positive `sun_anisotropy` emphasizes beams when
looking toward the sun (default 0.55, clamped to −0.9 through 0.9).
A zero step keeps the original mode. Retune density when switching modes.

With a perspective camera and a positive step, set
`Skybox.sun_ray_half_resolution` to true to integrate the first sun with a
single shadow map at half width and half height. This option defaults to
false. The pass shares the ambient occlusion depth buffer or generates it
when needed. On lit opaque surfaces the renderer weights four neighbours
by proximity and depth. If none match, it integrates the original ray at
that pixel. Other suns keep their usual path. Grain can appear smoother
and very thin beams may lose some contrast.

When ambient occlusion is active, the ray pass also applies its 3 × 3
bilateral filter. The profiler lists this as
`Volumetric sunlight + occlusion filter`. With unchanged view, opaque geometry
and occlusion settings, the renderer can reuse normals, depth and raw
occlusion. Those passes disappear from the profile during reuse. Rays still
integrate every frame. Temporal upscaling or spatially chunked opaque
instance batches disable reuse.

With half-resolution rays enabled, `Skybox.sun_contact_distance` sets
the contact shadow reach in scene units. Zero disables it by default.
Five depth samples follow the direction to the sun. They attenuate only
its direct light. Offscreen objects cannot contribute. Any visible surface
in the depth buffer can contribute even when excluded from the shadow map.

Enable `Skybox.sun_ray_temporal` with half-resolution rays to shift samples
between frames. A second RGBA16F target stores previous depth and scattering.
Reprojection rejects off-screen samples and incompatible depths. Moving
0.5 units or more discards history. Use this for scenes with a fixed sun.

Reprojection tests each of the four neighbours for depth agreement before
interpolation. Changes to density, anisotropy, step size or sample budgets
reset accumulation. A difference of at least 0.001 in length between sun
direction vectors cancels the history weight.

`Skybox.sun_ray_temporal_steps` caps new samples when history weight reaches
0.6. Zero (the default) retains the ordinary budget. With
`sun_ray_max_steps = 24` and a temporal cap of 12, stable regions take up to
12 samples across the entire segment. Newly exposed areas take up to 24.
Lower caps can increase noise and flicker through small openings. Moving
shadows at unchanged receiver depth can linger briefly.

`AmbientOcclusion.horizons` replaces the SSAO spiral with two perpendicular
slices of six samples each. It integrates the cosine between visible horizons
and keeps the bilateral filter. Each 2 × 2 group of half-resolution pixels
uses four orientations and four radial offsets. At constant depth the filter
weights all four positions equally, reducing shimmer during camera motion.
Both options default to false.

In HDR with MSAA, horizon occlusion uses the scene sample count for
half-resolution normals and depth. A cable or bevel covering only part
of a pixel can therefore contribute to the shadow. The renderer uses
the length of the averaged normal to preserve shading at creases.
On a face seen nearly edge on, the pixel centre can fall outside the
triangle. As the depth difference approaches the filter tolerance, the
renderer blends towards the depth at a covered point on the triangle.
It keeps pixel-centre positions for normal calculations.
At a silhouette, averaging depths can place a false blocker between two
surfaces. When the normal combines several orientations, the renderer
reduces the sample weight as the depth gap grows relative to the occlusion
radius.
This pass requires an additional multisampled target. With temporal
upscaling, the geometry pass keeps one sample per pixel.

Horizon samples near the tangent plane gain weight gradually.
At grazing angles, the renderer projects the depth error onto the surface
normal to preserve fine contacts. Where several faces share a pixel,
it gradually restores the full tolerance to limit shimmer on bevels.
When half-resolution sun rays use temporal history, the renderer also
reprojects ambient occlusion. It checks each sample’s depth and reduces
the history weight when occlusion changes sharply. Changing ambient
occlusion settings resets the shared history. This does not filter the
final colour.

With temporal half-resolution rays and `horizons`, each pixel cycles
through four orientations and offsets. When the view settles and the
inputs can be reused, it completes the cycle over three additional frames and holds the resulting
occlusion. Depth and normals stay cached throughout the cycle.

With half-resolution rays, the renderer normalizes occlusion weights
during full-resolution reconstruction. When the depth-tested weights
sum to less than 0.5, it fades occlusion to avoid extending shadows
past a silhouette.

## Baked indirect lighting

Assign a `Scene3D.IrradianceVolume` to `Skybox.irradiance` for diffuse lighting.
`origin` is the first probe centre, `spacing` is a positive uniform step
and `layers` counts Y slices. Supply a linear RGBA8 atlas with at least two
probes on each axis. Stack slices in increasing Y order starting at row zero.
Each slice contains four adjacent XZ tiles (X columns, Z rows) for the
constant, X, Y and Z coefficients. Each channel evaluates C + X·Nx + Y·Ny + Z·Nz
with the geometric normal. Multiply all coefficients by 255, adding
128 to signed coefficients after scaling. Set alpha to 255 for valid probes
and clear all four pixels for excluded probes.

The renderer interpolates valid probes in world space. Adjust `intensity`
to scale the result. Invalidate affected reflection probes after changing
the bake. See `FPSControllerTraining/Indirect.sx` for an offline bake.

## Surface variation and foliage

`Material.mottling` varies the base colour at three scales in world space.
Use it on static terrain or stone, since moving objects would slide through
the pattern. `Material.translucency` lets thin surfaces receive diffuse light
from behind, subject to the same shadow test. It leaves opacity and specular
lighting unchanged. Both controls range from 0 to 1 and default to 0.

For static surfaces, `Material.roughness_variation` modulates roughness
after sampling the ORM texture. It shares the three world-space scales of
`mottling` and works even when base colour variation is off.

`Material.clearcoat` adds a dielectric coating that shares the surface
normal. Direct lighting uses a second GGX lobe. The coat reflects the sky
or local probe without a second screen-space trace. Its `clearcoat_roughness`
defaults to 0.18 and is clamped to 0.08–1. Both variation and coat strengths
range from 0 to 1 and default to 0. Enabling either also broadens highlights
where normals vary sharply across a pixel.

`Material.relief` perturbs normals using a fixed world-space pattern.
`Material.shadow_gaps` opens gaps in projected foliage shadows while keeping
the silhouette opaque. Point light shadows remain solid.
`Material.wind_response` modulates normals using `Skybox.wind_phase` in
radians. Vertices and shadows stay fixed. All three material controls range
from 0 to 1 and default to 0.

For outdoor scenes with a level floor, `Skybox.ground_bounce` approximates
warm diffuse reflection near Y = 0. Its intensity defaults to zero and falls
by half every 1.82 world units.

For a bounce that follows sunlit patches, leave `ground_bounce` at zero and
set `sun_ground_albedo` to the ground's linear reflectance. The default
black disables this calculation.

```silex
let sky = Scene3D.Skybox.procedural(Scene3D.ProceduralSky.afternoon())
    ..sun_ground_albedo = Color.rgb(0.46,0.35,0.26)
    ..sun_ground_height = 0.0 ..sun_ground_radius = 1.65
```

The renderer assumes a horizontal plane at `sun_ground_height` (default Y = 0).
It interpolates four shadow samples per sun with a single orthographic
shadow map. `sun_ground_radius` controls both the world-space grid spacing
and the height at which the bounce halves (default 1). A nonpositive radius
disables the effect. Ambient occlusion attenuates this diffuse bounce on
nonmetallic surfaces. Objects can block sunlight reaching the ground.
Visibility from the ground to the receiver is not tested.

## Cull invisible geometry

Pass a `Scene3D.OcclusionCulling()` instance to `Scene3D.Plugin(culling:visibility)`
to filter index ranges in the main view. With no boxes, only the camera frustum
applies. For perspective views, `visibility.add_box(center,size)` declares a
world-axis-aligned occluder. Both arguments are `Math.Vec3` values giving the
center and full dimensions. Keep the entire box inside a visible, closed,
opaque solid, inset from bevels. Call `visibility.clear()` and rebuild the list
before moving or removing the solids. A box across an opening can hide scenery.

The renderer divides opaque meshes of at least 384 triangles into ranges of
192 triangles. Filtering applies to single-model batches with an identity
transform and no wind animation. Group nearby triangles together when building
the mesh. Adjacent visible ranges share one draw. Shadows and probes keep their
own visibility tests. `frustum_triangles()` and `occluded_triangles()` count
rejections during the last preparation, once per range across all passes.
Measure draw calls and frame times along your route as well.

For static opaque meshes, call `mesh.spatially_grouped()` once before adding
the result to the catalog. The returned mesh keeps the vertices and reorders
complete 192-triangle ranges by extent and proximity (Morton order). A partial
tail stays in place. Winding and the source mesh are preserved. Avoid this
operation when triangle order matters, for example with transparent surfaces,
overlapping coplanar faces or application references to triangle IDs.

With `visibility.merge_gap_triangles = 192`, two visible ranges separated by
one rejected range share a draw. The GPU also receives the intervening range,
which no longer contributes to rejection counts. Leading and trailing hidden
ranges remain culled. This independent option defaults to zero. Compare the
cost of the extra triangles with the savings in draw calls.

## Limit CPU render ahead

With `Scene3D.Plugin(hdr:true, limit_render_ahead:true)`, the renderer requests
a GPU fence when it submits the screen maps. It submits HDR Forward shading
and post-processing before waiting for that fence. The loop can then poll
input while the GPU finishes rendering. This setting leaves the presentation
queue depth and present mode unchanged.

The option defaults to off. It has no effect without both screen maps and
HDR rendering, during occlusion preview, or with per-pass profiling. Compare
throughput and latency on the target device before enabling it.

## Per-pass profiling

Create a `Scene3D.PassProfile()` and pass it to
`Scene3D.Plugin(hdr:true, pass_profile:profile)`. After warmup, call
`profile.reset()`. Each entry in `profile.timings()` gives the pass name,
execution count `samples`, accumulated time `total_ms` and maximum `peak_ms`.
Divide the total by the count for the mean. Cached passes can be absent
during the measurement window.

Screen maps, HDR Forward, temporal reconstruction and bloom accumulate their
target areas in `total_pixels`. When this counter is positive, divide
`total_ms * 1000000` by `total_pixels` for milliseconds per megapixel. Each
target pixel counts once regardless of MSAA. The result includes fixed pass
overhead and geometry. Zero indicates an untracked pass area.

This diagnostic splits submissions and drains prior GPU work before timing
each submission through fence completion. Durations include driver and
synchronization latency and exclude command recording. Adding them does
not predict frame throughput. Measure FPS with the default `pass_profile:null`.

The depth prepass shares the HDR Forward pass. Probe capture groups six
faces and mip generation. Final composition, presentation and direct
non-HDR drawing belong to the shared GFX.Rendering pass and are excluded.

## PBR specialization

`Scene3D.Plugin(specialize_pbr:true)` enables three Forward variants for
single-sided, lit opaque surfaces with albedo, normal and metallic/roughness
maps. They use a screen map or a local probe.

A local probe variant evaluates the single sun that supplies the half-resolution
ray map directly. It requires a shared ORM texture, no emission texture,
no screen-space reflections and no analytic sun bounce from the ground.
Compatible point lights, the irradiance volume, constant emission and shadows
remain active. The renderer rechecks these conditions each frame.

Even without specialization, Forward shading and probe captures sample the
ORM texture once when occlusion and metallic/roughness use the same image,
UV offset, scale and rotation. If any of these differ, each map is sampled
independently.

Each frame the renderer checks for at most eight lights, all unshadowed
points or suns with at most one shadow projection each. Otherwise it falls
back to the general shader. Panels, procedural relief, wind and translucency
keep the general path. This option defaults to off.

## Depth prepass

`Scene3D.Plugin(depth_prepass:true)` primes depth with visible opaque batches
before shading materials. Both stages share the GPU render pass, resolution
and MSAA samples. Masked and transparent surfaces keep their usual paths.

This option defaults to false. Measure its effect on your target camera and
hardware. Overlapping surfaces may save lighting work at the cost of submitting
opaque triangles twice.

## Reconstruction and reflections

With `Scene3D.Plugin(hdr:true, temporal_upscaling:true)`, perspective views
jitter samples over four frames. The renderer reconstructs HDR colour at
output resolution before tone mapping. Two RGBA16F targets store colour and
depth at a cost of 16 bytes per output pixel. Reprojection follows camera
motion, rejects incompatible depth and clamps history to neighbouring
colours. Resizing or moving at least 0.5 units rejects history. Use this
mode for opaque output. Half-resolution object motion vectors cover rigid
opaque meshes that retain the same entity in a single-object batch.
Instanced groups and deformations use camera motion alone and may leave trails.

The plugin’s `hdr_target_fps` defaults to zero. A positive value adjusts
internal resolution between 70 and 100% of the HDR cap in steps of 7.5
percentage points. The one-second loop sample includes CPU work and
presentation. Disable it for fixed-resolution comparisons.

With `ReflectionProbe(..., ggx:true)`, each capture filters all six faces
according to roughness. This needs a temporary second cubemap.
With temporal reconstruction enabled, `Skybox.screen_reflections` also
searches the previous image for reflections on smooth surfaces. The local
probe remains visible off screen and on ray misses. All three options
default to false.

## HDR composition

`Scene3D.Plugin(hdr:true)` renders the 3D scene into an RGBA16F target before
the final display transform. Direct rendering remains the default and takes
over if the format or required sample count is unavailable. The target clears
to black without a sky and keeps its depth internal. Draw UI after this pass.

The plugin's `hdr_max_height` caps the internal height in pixels while
preserving aspect ratio. Zero keeps native resolution. Use `hdr_samples`
to select scene MSAA independently of output MSAA. The scene inherits the
output sample count if the request is absent or unsupported. Composition
and UI retain the window resolution.

In HDR mode, `ToneMapping.bloom` sets the halo strength across three scales.
Zero skips all three filter passes. `ToneMapping.grading` ranges from 0 to 1
and cools shadows while warming highlights. Both effects default to zero.
The isolated SSAO view bypasses both.

In HDR composition, `ToneMapping.sharpness` enhances detail before adding
bloom. The shader clamps the strength to the 0–1 range. At zero (the default)
it skips the four neighboring samples. The shader compares opposite neighbors on
each axis. It dampens thin lines where the gradient reverses and reduces
gain near high-contrast edges. Single-pixel highlights can therefore appear
less pronounced both in motion and at rest.
