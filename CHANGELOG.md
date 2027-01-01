# Changelog

## [0.6.0] - 2027-01-01

- Reduce false shadows on walls behind suspended objects with HDR MSAA horizon occlusion.
- Reduce shadow fluctuations along thin ribs during camera motion with HDR MSAA horizon occlusion.
- Adjust the horizon depth tolerance at grazing angles to preserve ground contact shadows.
- Reduce contact shadow shimmer on thin edges by multisampling geometry for HDR horizon occlusion.
- Stabilize contacts at rest with temporal rays by cycling through four horizon orientations.
- Fix lighting jumps in the specialized PBR shader with a local probe and half-resolution sun rays.
- Preserve more ambient occlusion on sloping surfaces during full-resolution reconstruction.

- Reduce shimmer on bevels and ground contacts by weighting horizon samples and reusing ambient occlusion with temporal sun rays.

- Reduce shimmer on fine lines and contact shadows when HDR sharpening is enabled.

- Reduce horizon occlusion shimmer during camera motion by matching the sample pattern to the bilateral filter.

- Smooth stair steps in soft sun shadows and reduce hatching in horizon-based ambient occlusion.

- Fuse ambient occlusion filtering with half-resolution sun rays and reuse normals, depth and raw occlusion while inputs stay unchanged.

- Track screen and HDR render target areas in `PassTiming.total_pixels`.

- Specialize Forward shading for local probes with one sun, half-resolution rays and a shared ORM texture.

- Add `Mesh.spatially_grouped()` for static meshes and `OcclusionCulling.merge_gap_triangles` to reduce draw calls.

- Add `OcclusionCulling` to skip triangle ranges outside the frustum or hidden by declared opaque volumes.

- Add `limit_render_ahead` to bound CPU lead during HDR rendering with screen maps.

- Reuse one anisotropic sample for matching ORM channels in generic Forward shading and reflection probe captures when the image and UV transform match.

- Reuse rasterized reciprocal clip W for Forward occlusion and sunlight reconstruction, saving one interpolated component while preserving offscreen viewport mapping and MSAA coverage.

- Resolve depth-guided sunlight before the Forward light loop and sample temporal history once per pixel when the view-projection matrix is unchanged.

- Optimized projected PCSS shadows by sharing blocker coordinates and using hardware edge clamping for full-atlas projections.

- Added optional fence-based pass profiling and optimized point lights, grain, volumetric rays and horizon occlusion.

- Optional Forward PBR specialization for mapped opaque surfaces with screen lighting or local reflections.

- Added per-tap depth rejection and an optional `Skybox.sun_ray_temporal_steps` budget for reprojected sun rays.

- Added optional temporal HDR reconstruction, adaptive resolution, GGX probe filtering and screen-space reflections.

- Added baked directional diffuse lighting, horizon-based ambient occlusion and temporal reprojection for half-resolution sun rays.

- Added an optional opaque Forward depth prepass with `Scene3D.Plugin(depth_prepass:true)`.

- Optional half-resolution volumetric sunlight with depth-guided reconstruction via `Skybox.sun_ray_half_resolution`.

- Set a per-ray sample budget with `Skybox.sun_ray_max_steps` for world-space sun scattering. The default remains 64.

- Added diffuse ground bounce driven by sun shadows and ambient occlusion.

- Added world-space sampling and anisotropic scattering for sunlight through narrow openings.

- Added `ReflectionProbe` for local reflections on lit opaque materials with box projection and cached HDR capture.

- Fixed dark triangles at point shadow face seams on stairs.

- Skip sky shading behind opaque surfaces, adapt shadow filtering and sunlight scattering, and composite bloom with one bilinear read per level. Reuse a noise table for clouds and skip missing material maps.

- Cached shadows update only faces whose projection changes while casters and atlas layout stay stable. HDR scenes can set a height limit and MSAA independently of the output.

- Procedural skies integrate sunlight through a cumulus layer and move nearby wisps at a different speed.

- Added optional HDR composition with bloom and grading, surface relief, gaps in foliage shadows, wind-driven normals and approximate ground bounce.

- Optional single scattering uses the sun shadow map along the camera ray.

- Materials support world-space mottling and diffuse translucency for foliage.

- Added an afternoon sky, drifting cloud controls and distance haze on lit surfaces.

- Short-range point lights share the atlas more efficiently with a fixed sun. The plugin’s optional `cache_shadows` setting reuses unchanged shadow maps.

- Camera and SSAO pipelines now use the depth format selected in GFX.Rendering.

- Added the isolated `AmbientOcclusion3D.visualize` view. SSAO now uses triangle normals and a depth-aware filter to reduce banding at corners.

- Added optional screen-space ambient occlusion. Toggle the `AmbientOcclusion3D` resource at runtime. It is off by default.

- Point shadows cull batches and spatial chunks against each face. Forward shading skips out-of-range point lights and uses a separate opaque path without alpha clipping. Submission statistics may change.

## [0.5.0] - 2026-12-27

- A model instance can release the entities and assets created during instantiation.

- Sun shadow filtering accounts for the slope of the receiving surface. Higher sun shadow softness also widens filtering near contacts, where jagged edges were most visible.

## [0.4.0] - 2026-11-09

- Refresh batch visibility bounds when the mesh radius changes, even with unchanged transforms, keeping deforming world-space geometry visible as it travels.

- `Geometry.Cylinder.make` creates a configurable closed cylinder with radial normals, separate caps, a UV seam and dimension/resolution validation.

- Adopts one `Result` declaration: an ordinary call returns the value or
  stops the program on failure; `try call()` keeps the `Result`. Existing calls
  storing results and propagating failures are made explicit. This version
  requires Silex 0.48.0 or newer and the coordinated dependency versions.

- Preserve Canvas clips in `CanvasPanel` and explicitly reject mesh conversion through `Meshes.add_canvas_geometry`.

- Vector meshes built from Canvas lines using a fallback font retain separate outline caches per face.

- `ViewportAxisController3D` automatically installs its widget and camera with their graphical dependencies. Explicit settings and an explicitly requested first-person camera are preserved.
